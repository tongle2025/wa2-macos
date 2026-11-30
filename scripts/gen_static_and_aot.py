#!/usr/bin/env python3
"""Generate static-data, shared-aot, codepages, and derived AOT units on macOS."""
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
ROOT = REPO_ROOT / "engine"
TOOL = REPO_ROOT / "build/winrecomp/winrecomp"
EXE = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else (REPO_ROOT / "input/WA2_chs.exe")


def write_text(path: Path, value: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists() or path.read_text(encoding="utf-8") != value:
        with path.open("w", encoding="utf-8", newline="\n") as f:
            f.write(value)


def step1_winrecomp():
    profile = json.loads((ROOT / "config/wa2.json").read_text())
    extra_seeds = [0x456650, 0x456680, 0x456690, 0x4566B0]
    seed_set = sorted(set(profile["seeds"]) | set(extra_seeds))
    seeds = []
    for s in seed_set:
        seeds += ["--seed", hex(s)]

    (ROOT / "logs").mkdir(parents=True, exist_ok=True)
    subprocess.run([str(TOOL), "coverage", str(EXE), str(ROOT / "logs/coverage.json"), *seeds], check=True)
    cov = json.loads((ROOT / "logs/coverage.json").read_text())
    print("Coverage:", cov["admitted_instructions"], "unsupported:", len(cov["unsupported"]))
    if cov["unsupported"]:
        raise RuntimeError(f"Unsupported instructions: {cov['unsupported']}")

    subprocess.run([str(TOOL), "cfg", str(EXE), str(ROOT / "logs/cfg.json"), *seeds], check=True)
    out_dir = ROOT / "generated/wa2-win64"
    if out_dir.exists():
        shutil.rmtree(out_dir)
    subprocess.run([str(TOOL), "project", str(EXE), str(out_dir), *seeds], check=True)
    print("Step 1 (WinRecomp) complete.")


def step2_static_data(include_weather_batch=False):
    graph = json.loads((ROOT / "logs/cfg.json").read_text())
    metadata = graph["image"]
    native = json.loads((ROOT / "port/native_functions.json").read_text())
    loops = json.loads((ROOT / "config/native_loops.json").read_text())["loops"]
    identity = native["input_sha256"]
    (code,) = [s for s in metadata["sections"] if s["characteristics"] & 0x20000000]
    code_base = metadata["image_base"] + code["rva"]
    exe_bytes = EXE.read_bytes()
    payload_size = max(s["raw_offset"] + s["raw_size"] for s in metadata["sections"])
    if len(exe_bytes) != payload_size:
        raise ValueError(f"EXE size {len(exe_bytes)} != payload_size {payload_size}")

    out = ROOT / "generated/static-data"
    out.mkdir(parents=True, exist_ok=True)
    chunks = []
    specs = [("headers", 0, min(s["raw_offset"] for s in metadata["sections"]))] + [
        (s["name"].lstrip("."), s["raw_offset"], s["raw_size"]) for s in metadata["sections"]
    ]
    for name, offset, size in specs:
        value = exe_bytes[offset : offset + size]
        if len(value) != size:
            raise ValueError("truncated static data")
        if name == code["name"].lstrip("."):
            for inst in graph["instructions"]:
                raw = bytes.fromhex(inst["bytes"])
                at = inst["address"] - code_base
                if at < 0 or value[at : at + len(raw)] != raw:
                    raise ValueError(f"CFG/EXE mismatch at {inst['address']:#x}")
        inc = "\n".join(
            ",".join(str(b) for b in value[i : i + 32]) + ","
            for i in range(0, len(value), 32)
        ) + "\n"
        write_text(out / f"{name}.inc", inc)
        chunks.append(dict(name=name, offset=offset, bytes=size, sha256=hashlib.sha256(value).hexdigest()))

    write_text(
        out / "static_data.hpp",
        "#pragma once\n#include <cstdint>\n#include <span>\nnamespace wa2::aot {\n"
        f"inline constexpr std::uint32_t static_code_base={code_base}u;\n"
        f'extern const std::uint8_t static_code_bytes[{code["raw_size"]}];\n'
        "struct NativeCodeContract {std::uint32_t entry,size;};\n"
        "std::span<const NativeCodeContract> native_code_contracts() noexcept;\n}\n",
    )

    cpp = [
        "// Initial RAM from user WA2_chs.exe.",
        "#include <winrecomp/image.hpp>",
        "#include <algorithm>",
        '#include "static_data.hpp"',
        "namespace wa2::aot {",
    ]
    for chunk in chunks:
        symbol = "static_code_bytes" if chunk["name"] == code["name"].lstrip(".") else chunk["name"]
        cpp += [f"const std::uint8_t {symbol}[]={{", f'#include "{chunk["name"]}.inc"', "};"]

    cpp += [
        "std::span<const NativeCodeContract> native_code_contracts() noexcept{",
        "static constexpr NativeCodeContract contracts[]={",
    ]
    contracts = {f["start"]: f for f in native["functions"]}
    weather_path = ROOT / "generated/shared-aot/weather_batch.json"
    for loop in loops:
        if loop.get("code_verification") == "shared_aot_direct_closure":
            if include_weather_batch and weather_path.exists():
                continue
            continue
        if loop["entry"] in contracts:
            raise ValueError("duplicate native code contract")
        contracts[loop["entry"]] = {"start": loop["entry"], "end": loop["end"]}

    for function in sorted(contracts.values(), key=lambda f: f["start"]):
        cpp.append(f'{{{function["start"]}u,{function["end"]-function["start"]}u}},')
    cpp += [
        "};return contracts;}",
        "wr::Image initial_image(){",
        "wr::Image image;",
        f"image.static_input_identity={json.dumps(identity)};",
        f'image.base={metadata["image_base"]}u;image.entry={metadata["entry"]}u;image.size={metadata["image_size"]}u;',
        f'image.headers_size={chunks[0]["bytes"]}u;image.bytes.resize({payload_size}u);',
    ]
    for chunk in chunks:
        symbol = "static_code_bytes" if chunk["name"] == code["name"].lstrip(".") else chunk["name"]
        cpp.append(f'std::copy(std::begin({symbol}),std::end({symbol}),image.bytes.begin()+{chunk["offset"]});')
    for section in metadata["sections"]:
        vals = ",".join(str(section[k]) + "u" for k in ("rva", "virtual_size", "raw_offset", "raw_size", "characteristics"))
        cpp.append(f'image.sections.push_back({{{json.dumps(section["name"])},{vals}}});')
    for idx, item in enumerate(metadata["directories"]):
        cpp.append(f'image.directories[{idx}]={{{item["rva"]}u,{item["size"]}u}};')
    for item in metadata["imports"]:
        ordinal = str(item["ordinal"]) if item["ordinal"] is not None else "std::nullopt"
        cpp.append(f'image.imports.push_back({{{json.dumps(item["dll"])},{json.dumps(item["name"])},{item["iat"]}u,{ordinal}}});')
    for kind in ("exports", "tls_callbacks"):
        for entry in metadata[kind]:
            cpp.append(f"image.{kind}.insert({entry}u);")
    cpp += ["return image;", "}", "}"]
    write_text(out / "image.cpp", "\n".join(cpp) + "\n")
    print(f"Step 2 (static-data) complete: {payload_size} bytes.")


def step3_shared_aot():
    sys.path.insert(0, str(ROOT / "scripts"))
    import types

    # Provide stub modules so generate_shared_aot skips private Ghidra cache checks
    # (0x456650 is already lifted directly by winrecomp with --seed 0x456650).
    stub_ext = types.ModuleType("extend_cached_callbacks")
    def _ext(graph, bodies, provenance, root=ROOT):
        graph.setdefault("cached_callback_extensions", {
            "extension_entries": [0x456650, 0x456680, 0x456690, 0x4566B0],
        })
    stub_ext.extend = _ext
    sys.modules["extend_cached_callbacks"] = stub_ext

    stub_rec = types.ModuleType("recover_cached_callbacks")
    def _rec(graph, bodies, provenance, root=ROOT):
        graph.setdefault("cached_callback_audit", {"restored_entries": []})
    stub_rec.extend = _rec
    sys.modules["recover_cached_callbacks"] = stub_rec

    import generate_shared_aot
    generate_shared_aot.main()
    print("Step 3 (shared-aot) complete.")


def step4_aux_generators():
    scripts = [
        "scripts/generate_codepages.py",
        "scripts/generate_trigonometry_tables.py",
        "scripts/generate_graphics_abi.py",
        "scripts/prepare_shared_chroma.py",
        "scripts/prepare_shared_language.py",
        "scripts/prepare_shared_progress.py",
        "scripts/prepare_shared_text_flow.py",
    ]
    for s in scripts:
        p = ROOT / s
        if p.exists():
            print(f"Running {s}...")
            subprocess.run([sys.executable, str(p)], cwd=str(ROOT), check=True)
    print("Step 4 (auxiliary generators) complete.")


if __name__ == "__main__":
    step1_winrecomp()
    step2_static_data()
    step3_shared_aot()
    step4_aux_generators()
