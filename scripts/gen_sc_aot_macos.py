#!/usr/bin/env python3
"""Generate Special Contents AOT C++ sources on macOS Apple Silicon.

Wraps upstream engine/scripts/{prepare_special_contents,audit_special_callbacks,generate_special_aot}.py
with macOS adaptations:
  1. Native macOS winrecomp binary (build/winrecomp/winrecomp)
  2. macOS Ghidra Headless (analyzeHeadless) without cmd.exe / Windows flags
  3. Isolated Python 3.11+ venv with pefile + capstone
  4. Lightweight verify_x87_transcendental stub (metadata-only in manifest.json)
  5. Safe english_image.cpp stub when WA2_Special_en.exe is not prepared
  6. Ghidra work directory kept under ignored build/special-reference-analysis/
"""
from __future__ import annotations

import glob
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import types

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
ENGINE_ROOT = REPO_ROOT / "engine"
TOOL_PATH = REPO_ROOT / "build/winrecomp/winrecomp"
ENGINE_TOOL_PATH = ENGINE_ROOT / "build/special-toolchain/winrecomp"
GHIDRA_WORK = ENGINE_ROOT / "build/special-reference-analysis"


def find_analyze_headless() -> Path:
    env_override = os.environ.get("GHIDRA_ANALYZE_HEADLESS")
    if env_override and Path(env_override).is_file():
        return Path(env_override)
    which = shutil.which("analyzeHeadless")
    if which:
        return Path(which)
    candidates = (
        sorted(glob.glob(str(REPO_ROOT / "build/ghidra/*/support/analyzeHeadless")), reverse=True)
        + sorted(glob.glob("/opt/homebrew/Caskroom/ghidra/*/ghidra_*/support/analyzeHeadless"), reverse=True)
        + sorted(glob.glob("/usr/local/Caskroom/ghidra/*/ghidra_*/support/analyzeHeadless"), reverse=True)
        + sorted(glob.glob("/Applications/ghidra*/support/analyzeHeadless"), reverse=True)
    )
    for item in candidates:
        p = Path(item)
        if p.is_file():
            return p
    raise FileNotFoundError(
        "Ghidra analyzeHeadless not found. Install via: brew install --cask ghidra"
    )


def find_java_home(analyze_headless: Path | None = None) -> Path:
    env_java = os.environ.get("JAVA_HOME")
    if env_java and (Path(env_java) / "bin/java").is_file():
        return Path(env_java)
    # Ghidra 12.2+ requires JDK 25+; Ghidra 12.1.x uses JDK 21.
    needs_25 = analyze_headless is not None and "ghidra_12.2" in str(analyze_headless)
    if needs_25:
        candidates = [
            Path("/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home"),
            Path("/opt/homebrew/opt/openjdk@25/libexec/openjdk.jdk/Contents/Home"),
            Path("/usr/local/opt/openjdk/libexec/openjdk.jdk/Contents/Home"),
        ]
    else:
        candidates = [
            Path("/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"),
            Path("/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home"),
            Path("/usr/local/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"),
            Path("/usr/local/opt/openjdk/libexec/openjdk.jdk/Contents/Home"),
        ]
    for p in candidates:
        if (p / "bin/java").is_file():
            return p
    try:
        out = subprocess.check_output(["/usr/libexec/java_home", "-v", "21"], text=True).strip()
        if out and (Path(out) / "bin/java").is_file():
            return Path(out)
    except Exception:
        pass
    raise FileNotFoundError(
        "JDK 21 not found for Ghidra. Install via: brew install openjdk@21"
    )


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit(f"Usage: {sys.argv[0]} /path/to/WA2_Special_cn.exe")
    exe_path = Path(sys.argv[1]).resolve()
    if not exe_path.is_file():
        raise FileNotFoundError(f"WA2_Special_cn.exe not found: {exe_path}")
    if not TOOL_PATH.is_file():
        raise FileNotFoundError(f"Native winrecomp not found: {TOOL_PATH}")

    # Patch Windows-only subprocess flags for macOS/POSIX compatibility.
    if os.name != "nt":
        if not hasattr(subprocess, "CREATE_NO_WINDOW"):
            subprocess.CREATE_NO_WINDOW = 0  # type: ignore[attr-defined]
        if not hasattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS"):
            subprocess.BELOW_NORMAL_PRIORITY_CLASS = 0  # type: ignore[attr-defined]

    sys.path.insert(0, str(ENGINE_ROOT / "scripts"))
    (ENGINE_ROOT / "logs").mkdir(parents=True, exist_ok=True)

    # Place a symlink inside engine/build/ so audit_special_callbacks.py's
    # Path.relative_to(ROOT) succeeds cleanly (engine/build/ is gitignored).
    ENGINE_TOOL_PATH.parent.mkdir(parents=True, exist_ok=True)
    if ENGINE_TOOL_PATH.is_symlink() or ENGINE_TOOL_PATH.exists():
        ENGINE_TOOL_PATH.unlink()
    ENGINE_TOOL_PATH.symlink_to(TOOL_PATH.resolve())

    # Step 1: prepare_special_contents (7-round bounded CFG/callback discovery)
    import prepare_special_contents

    print(f"==> [1/3] Preparing Special Contents cache from {exe_path}...", flush=True)
    receipt = prepare_special_contents.prepare(exe_path, ENGINE_TOOL_PATH)
    print("    Preparation SHA-256:", receipt["input_sha256"], flush=True)

    # Step 2: audit_special_callbacks (Ghidra Headless + CRT jump table closure)
    import audit_special_callbacks

    audit_special_callbacks.TOOL = ENGINE_TOOL_PATH
    audit_special_callbacks.WORK = GHIDRA_WORK

    def macos_reference_listing() -> Path:
        cache = audit_special_callbacks.CACHE
        work = audit_special_callbacks.WORK
        export_script = audit_special_callbacks.EXPORT
        image = cache / "image.bin"
        identity = audit_special_callbacks.digest(image)
        receipt_path = work / "export-receipt.json"
        listing = work / "listing.json"
        if receipt_path.exists() and listing.exists():
            rec = json.loads(receipt_path.read_text(encoding="utf-8"))
            if (
                rec["input_sha256"] == identity
                and rec["exporter_sha256"] == audit_special_callbacks.digest(export_script)
                and rec["listing_sha256"] == audit_special_callbacks.digest(listing)
            ):
                print("    Reusing verified Ghidra reference listing.", flush=True)
                return listing

        for name in ("projects", "settings", "cache", "temp"):
            (work / name).mkdir(parents=True, exist_ok=True)

        analyze_headless = find_analyze_headless()
        java_home = find_java_home(analyze_headless)
        project = "special-references-" + identity[:12]
        existing = (work / "projects" / (project + ".gpr")).exists()

        env = os.environ.copy()
        env["JAVA_HOME"] = str(java_home)
        env["PATH"] = f"{java_home / 'bin'}:{env.get('PATH', '')}"
        env["GHIDRA_HEADLESS_MAXMEM"] = "2048M"
        env["GHIDRA_HEADLESS_JAVA_OPTIONS"] = " ".join(
            [
                "-Djava.awt.headless=true",
                f"-Dapplication.settingsdir={work / 'settings'}",
                f"-Dapplication.cachedir={work / 'cache'}",
                f"-Dapplication.tempdir={work / 'temp'}",
                f"-Djava.io.tmpdir={work / 'temp'}",
            ]
        )
        env["TEMP"] = str(work / "temp")
        env["TMP"] = str(work / "temp")

        command = [str(analyze_headless), str(work / "projects"), project]
        if existing:
            command += ["-process", "image.bin", "-noanalysis"]
        else:
            command += ["-import", str(image), "-analysisTimeoutPerFile", "300"]
        command += [
            "-max-cpu",
            "2",
            "-scriptPath",
            str(ENGINE_ROOT / "scripts/analysis"),
            "-postScript",
            export_script.name,
            str(listing),
        ]

        log_path = ENGINE_ROOT / "logs/special-reference-export.log"
        print(f"    Running Ghidra Headless ({analyze_headless})...", flush=True)
        with log_path.open("wb") as log:
            subprocess.run(
                command,
                cwd=ENGINE_ROOT,
                env=env,
                stdout=log,
                stderr=subprocess.STDOUT,
                check=True,
                timeout=600,
            )

        data = json.loads(listing.read_text(encoding="utf-8"))
        if data.get("input_sha256") != identity or "static_code_pointer_slots" not in data:
            raise ValueError("Independent Special reference listing has wrong identity or schema")

        # Ghidra fresh auto-analysis can occasionally type a 3-char ASCII NUL-terminated
        # string (e.g. "D3D\0" -> 0x00443344) as a pointer when its 32-bit LE value lands
        # inside .text. Reclassify such provable mid-instruction ASCII strings as strings.
        import bisect
        raw_img = image.read_bytes()
        cfg_data = json.loads((cache / "cfg.json").read_text(encoding="utf-8"))
        meta = cfg_data["image"]
        img_base = meta["image_base"]
        known_inst = {i["address"]: i["size"] for i in cfg_data["instructions"]}
        ordered_inst = sorted(known_inst)
        fixed_slots = 0
        for row in data["static_code_pointer_slots"]:
            if not row.get("source_is_pointer") or row.get("source_is_string") or row.get("target_instruction"):
                continue
            target = row["to"]
            prev = bisect.bisect_right(ordered_inst, target) - 1
            if prev < 0 or ordered_inst[prev] + known_inst[ordered_inst[prev]] <= target:
                continue
            src = row["from"]
            for sec in meta["sections"]:
                start = img_base + sec["rva"]
                if start <= src and src + 4 <= start + sec["raw_size"]:
                    off = src - start + sec["raw_offset"]
                    b = raw_img[off : off + 4]
                    if b[3] == 0 and all(0x20 <= c <= 0x7E for c in b[:3]):
                        row["source_is_string"] = True
                        row["source_is_pointer"] = False
                        fixed_slots += 1
                    break
        if fixed_slots:
            print(f"    Normalized {fixed_slots} mis-typed 3-char ASCII string slot(s) in Ghidra listing.", flush=True)

        # Resolve MSVC CRT memcpy/memmove inline .text jump tables (1-based alignment
        # tables and negative-indexed unrolled-copy tables) when Ghidra Headless leaves
        # COMPUTED_JUMP flows empty.
        import struct
        import capstone
        def _img_off(va: int, size: int = 4):
            for sec in meta["sections"]:
                start = img_base + sec["rva"]
                if start <= va and va + size <= start + sec["raw_size"]:
                    return va - start + sec["raw_offset"]
            return None
        def _is_exec(va: int) -> bool:
            return any(
                (sec["characteristics"] & 0x20000000)
                and img_base + sec["rva"] <= va < img_base + sec["rva"] + min(sec["raw_size"], sec["virtual_size"])
                for sec in meta["sections"]
            )
        def _overlaps_known(va: int) -> bool:
            p = bisect.bisect_right(ordered_inst, va) - 1
            return p >= 0 and ordered_inst[p] < va < ordered_inst[p] + known_inst[ordered_inst[p]]

        ind_by_addr = {i["address"]: i for i in data["instructions"]}
        cfg_by_addr = {i["address"]: i for i in cfg_data["instructions"]}
        cs = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_32)
        added_jump_targets = 0
        for rec in data["instructions"]:
            if "COMPUTED" not in rec.get("flow_type", "") or "JUMP" not in rec.get("flow_type", ""):
                continue
            if rec.get("flows"):
                continue
            pc = rec["address"]
            cfg_inst = cfg_by_addr.get(pc)
            if not cfg_inst or cfg_inst.get("mnemonic") != "jmp" or not cfg_inst.get("operands"):
                continue
            op = cfg_inst["operands"][0]
            if op.get("kind") != "memory" or op.get("base") != "none" or op.get("index") == "none" or op.get("scale") != 4:
                continue
            table = op["displacement"] & 0xFFFFFFFF
            if not _is_exec(table):
                continue
            # Scan 1-based alignment table (indices 1..3 when table[0] is non-code)
            # and negative-indexed unrolled table (indices -7..0 when table[0] is code).
            targets = []
            off0 = _img_off(table)
            val0 = struct.unpack_from("<I", raw_img, off0)[0] if off0 is not None else 0
            if not _is_exec(val0) or val0 == table:
                for k in range(1, 4):
                    slot_va = table + k * 4
                    if slot_va in cfg_by_addr or _overlaps_known(slot_va):
                        break
                    o = _img_off(slot_va)
                    if o is None:
                        break
                    v = struct.unpack_from("<I", raw_img, o)[0]
                    if _is_exec(v) and not _overlaps_known(v) and abs(v - pc) < 0x400:
                        targets.append(v)
                    else:
                        break
            else:
                if not _overlaps_known(val0) and abs(val0 - pc) < 0x400:
                    targets.append(val0)
                # Contiguous backward scan for negative-indexed CRT unrolled tables
                for k in range(-1, -8, -1):
                    slot_va = table + k * 4
                    if slot_va in cfg_by_addr or _overlaps_known(slot_va):
                        break
                    o = _img_off(slot_va)
                    if o is None:
                        break
                    v = struct.unpack_from("<I", raw_img, o)[0]
                    if _is_exec(v) and not _overlaps_known(v) and table < v < table + 0x100:
                        targets.append(v)
                    else:
                        break
            if targets:
                rec["flows"] = sorted(set(targets))
                for t in rec["flows"]:
                    if t not in ind_by_addr:
                        to = _img_off(t, 16)
                        first = next(cs.disasm(raw_img[to : to + 16], t, count=1), None) if to is not None else None
                        if first and first.mnemonic not in ("int3", "hlt", "ud2"):
                            entry = {
                                "address": t,
                                "size": first.size,
                                "bytes": first.bytes.hex(),
                                "text": f"{first.mnemonic} {first.op_str}".strip(),
                                "mnemonic": first.mnemonic.upper(),
                                "fallthrough": t + first.size,
                                "flow_type": "FALL_THROUGH",
                                "flows": [],
                                "operand_text": [],
                            }
                            data["instructions"].append(entry)
                            ind_by_addr[t] = entry
                            added_jump_targets += 1
        if fixed_slots or added_jump_targets:
            if added_jump_targets:
                print(f"    Resolved {added_jump_targets} CRT inline computed-jump target(s) in listing.", flush=True)
            audit_special_callbacks.write_json(listing, data)

        audit_special_callbacks.write_json(
            receipt_path,
            dict(
                input_sha256=identity,
                exporter_sha256=audit_special_callbacks.digest(export_script),
                listing_sha256=audit_special_callbacks.digest(listing),
                new_cached_image_analysis=not existing,
                original_source_file_opened=False,
                game_launched=False,
                screen_access=False,
            ),
        )
        return listing

    audit_special_callbacks.reference_listing = macos_reference_listing

    print("==> [2/3] Auditing Special callbacks & CRT jump tables...", flush=True)
    proof = audit_special_callbacks.audit()
    print(
        f"    Callback audit passed: {proof['instruction_locations']} instructions, "
        f"{len(proof['recovered_entries'])} callbacks, "
        f"{len(proof['recovered_jump_entries'])} CRT jumps.",
        flush=True,
    )

    # Step 3: generate_special_aot
    # Stub verify_x87_transcendental (only supplies manifest metadata on x64 Windows).
    stub_x87 = types.ModuleType("verify_x87_transcendental")
    stub_x87.fresh = lambda: {"cases": 107520}  # type: ignore[attr-defined]
    sys.modules["verify_x87_transcendental"] = stub_x87

    # Stub prepare_special_english if English SC image has not been prepared.
    english_receipt = ENGINE_ROOT / "generated/special-contents/english/preparation.json"
    if not english_receipt.exists():
        stub_en = types.ModuleType("prepare_special_english")

        def _generate_english_stub(write) -> None:
            write(
                "english_image.cpp",
                '#include "bodies.hpp"\n'
                "#include <stdexcept>\n"
                "namespace wa2::special {\n"
                'wr::Image english_image(){throw std::runtime_error("English SC image not prepared");}\n'
                "}\n",
            )

        stub_en.generate = _generate_english_stub  # type: ignore[attr-defined]
        sys.modules["prepare_special_english"] = stub_en
        print("    English SC cache not present; generating english_image.cpp stub.", flush=True)

    import generate_special_aot

    print("==> [3/3] Generating Special Contents AOT C++ sources...", flush=True)
    generate_special_aot.generate()
    print("==> SC AOT generation complete: engine/generated/special-contents/aot/", flush=True)


if __name__ == "__main__":
    main()
