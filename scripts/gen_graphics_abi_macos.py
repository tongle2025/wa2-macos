#!/usr/bin/env python3
"""Generate generated/graphics-abi/source_abi.hpp on macOS using MinGW-w64 d3d9 headers."""
import json
import re
import subprocess
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
REPO_ROOT = SCRIPT_DIR.parent
ROOT = REPO_ROOT / "engine"
SDK = SCRIPT_DIR / "d3d9-headers"
OUT = ROOT / "generated/graphics-abi"
BUILD = REPO_ROOT / "build/graphics-abi-build"

TYPES = [
    "D3DADAPTER_IDENTIFIER9", "D3DDISPLAYMODE", "D3DINDEXBUFFER_DESC", "D3DRASTER_STATUS",
    "D3DRECT", "D3DSURFACE_DESC", "D3DVERTEXBUFFER_DESC", "D3DVERTEXELEMENT9", "D3DVIEWPORT9",
    "D3DVSHADERCAPS2_0", "D3DPSHADERCAPS2_0", "D3DCAPS9",
]
ALIASES = ["D3DFORMAT", "D3DPOOL", "D3DDEVTYPE", "D3DRESOURCETYPE", "D3DMULTISAMPLE_TYPE"]

SHIM = r"""
#pragma once
#include <cstdint>
#include <cstddef>

#define WINAPI
#define STDMETHODCALLTYPE
#define STDMETHOD(m) virtual HRESULT m
#define STDMETHOD_(t,m) virtual t m
#define PURE = 0
#define THIS void
#define THIS_
#define DECLARE_INTERFACE(i) struct i
#define DECLARE_INTERFACE_(i,b) struct i : public b
#define DECLARE_INTERFACE_IID_(i,b,iid) struct i : public b
#define DECLARE_INTERFACE_IID(i,iid) struct i
#define BEGIN_INTERFACE
#define END_INTERFACE
#define INTERFACE
#define EXTERN_C extern "C"
#define DECLSPEC_SELECTANY
#define FAR
#define CONST const
#define IN
#define OUT
#define CALLBACK
#define APIENTRY
#define _COM_interface struct
#define _ANONYMOUS_UNION
#define _ANONYMOUS_STRUCT
#define DUMMYUNIONNAME
#define DUMMYSTRUCTNAME
#define __MINGW_EXTENSION
#define __MSABI_LONG(x) ((int32_t)(x))
#define _HRESULT_TYPEDEF_(sc) ((HRESULT)sc)
#define MAKE_HRESULT(sev,fac,code) ((HRESULT)(((uint32_t)(sev)<<31)|((uint32_t)(fac)<<16)|((uint32_t)(code))))
#define MAKEFOURCC(ch0, ch1, ch2, ch3) \
    ((uint32_t)(uint8_t)(ch0) | ((uint32_t)(uint8_t)(ch1) << 8) | \
    ((uint32_t)(uint8_t)(ch2) << 16) | ((uint32_t)(uint8_t)(ch3) << 24))

typedef uint32_t DWORD, UINT, ULONG, UINT32, *LPDWORD;
typedef int32_t LONG, INT, BOOL, WINBOOL, HRESULT;
typedef uint16_t WORD, USHORT, WCHAR;
struct LUID { uint32_t LowPart; int32_t HighPart; };
typedef uint8_t BYTE, UCHAR;
typedef char CHAR;
typedef float FLOAT;
typedef void VOID, *LPVOID, *PVOID, *HANDLE, *HWND, *HMONITOR, *HDC;
typedef const void *LPCVOID;
typedef const char *LPCSTR;
typedef uint64_t ULONGLONG, UINT64;
typedef int64_t LONGLONG, INT64;

struct GUID {
    uint32_t Data1;
    uint16_t Data2;
    uint16_t Data3;
    uint8_t Data4[8];
};
typedef GUID IID;
typedef const GUID& REFGUID;
typedef const IID& REFIID;

#define DEFINE_GUID(name, l, w1, w2, b1, b2, b3, b4, b5, b6, b7, b8) \
    static constexpr GUID name = { l, w1, w2, { b1, b2, b3, b4, b5, b6, b7, b8 } }

DEFINE_GUID(IID_IUnknown, 0x00000000, 0x0000, 0x0000, 0xc0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46);

struct POINT { int32_t x, y; };
struct RECT { int32_t left, top, right, bottom; };
struct PALETTEENTRY { uint8_t peRed, peGreen, peBlue, peFlags; };
struct RGNDATA { uint32_t dummy; };
union LARGE_INTEGER { int64_t QuadPart; };
struct IUnknown {
    virtual HRESULT QueryInterface(REFIID, void**) = 0;
    virtual ULONG AddRef() = 0;
    virtual ULONG Release() = 0;
};

#define _WINDEF_
#define _OBJBASE_H_
#define _WINGDI_
#define _WINUSER_
#define __RPC_H__
#define _WINDOWS_
"""

def main():
    BUILD.mkdir(parents=True, exist_ok=True)
    OUT.mkdir(parents=True, exist_ok=True)
    (BUILD / "win_shim.h").write_text(SHIM, encoding="utf-8")
    # Create empty stub headers that d3d9.h might #include
    for stub in ("stdlib.h", "objbase.h", "windows.h"):
        if stub != "stdlib.h":
            (BUILD / stub).write_text('#include "win_shim.h"\n', encoding="utf-8")

    headers = {name: (SDK / name).read_text(encoding="utf-8", errors="replace") for name in ("d3d9.h", "d3d9types.h", "d3d9caps.h")}
    renderer = (ROOT / "port/direct3d_sdl.cpp").read_text(encoding="utf-8")
    names = sorted(
        set(re.findall(r"\bD3D[A-Z_0-9]+\b", renderer))
        - set(TYPES + ALIASES + ["D3DMATRIX", "D3D9", "D3DPS_VERSION", "D3DVS_VERSION"])
    )
    guids = sorted(
        set(re.findall(r"\bIID_[A-Za-z0-9_]+\b", renderer))
        | {"IID_" + name for name in re.findall(r"\bQI\((IDirect\w+),", renderer)}
    )

    source = [
        '#include "win_shim.h"',
        "#define INITGUID",
        '#include "d3d9.h"',
        "#include <cstdio>",
        'int main(int argc,char** argv){if(argc!=2)return 2;auto* f=std::fopen(argv[1],"wb");if(!f)return 3;std::fputs("{\\"constants\\":{",f);',
    ]
    for index, name in enumerate(names):
        source.append('std::fprintf(f,"' + ("," if index else "") + '\\"' + name + '\\":%u",unsigned(' + name + "));")
    source.append('std::fputs("},\\"guids\\":{",f);')
    for index, name in enumerate(guids):
        source.append(
            'std::fprintf(f,"' + ("," if index else "") + '\\"' + name + '\\":[%u,%u,%u",unsigned(' + name + ".Data1),unsigned(" + name + ".Data2),unsigned(" + name + ".Data3));"
        )
        source.append("for(auto b:" + name + '.Data4)std::fprintf(f,",%u",unsigned(b));std::fputc(\']\',f);')
    source.append('std::fputs("},\\"sizes\\":{",f);')
    for index, name in enumerate(TYPES):
        source.append('std::fprintf(f,"' + ("," if index else "") + '\\"' + name + '\\":%zu",sizeof(' + name + "));")
    source.append('std::fputs("}}",f);return std::fclose(f)!=0;}')

    cpp = BUILD / "sdk_values.cpp"
    cpp.write_text("\n".join(source) + "\n", encoding="utf-8")
    exe = BUILD / "sdk_values"
    values = BUILD / "values.json"

    subprocess.run(
        ["clang++", "-std=c++20", "-O0", "-I", str(BUILD), "-I", str(SDK), str(cpp), "-o", str(exe)],
        check=True,
    )
    subprocess.run([str(exe), str(values)], check=True)
    values_json = json.loads(values.read_text(encoding="utf-8"))

    output = [
        "// Compiler SDK interface facts; no native Windows graphics API is called.",
        "#pragma once",
        "#include <cstdint>",
        "#include <array>",
        "namespace wa2::graphics::abi {",
        "using DWORD=std::uint32_t;using LONG=std::int32_t;using HRESULT=std::int32_t;",
        "struct GUID {std::uint32_t Data1;std::uint16_t Data2,Data3;std::array<std::uint8_t,8> Data4;bool operator==(const GUID&)const=default;};",
        "constexpr bool IsEqualIID(const GUID& a,const GUID& b){return a==b;}",
        "struct RECT {std::int32_t left,top,right,bottom;};struct PALETTEENTRY {std::uint8_t peRed,peGreen,peBlue,peFlags;};",
        "#pragma pack(push,4)",
        "struct LARGE_INTEGER {std::uint64_t QuadPart;};",
        "struct D3DMATRIX {float m[4][4];};",
    ]
    output += ["using " + name + "=std::uint32_t;" for name in ALIASES]
    replacements = {
        "DWORD": "std::uint32_t", "UINT": "std::uint32_t", "WINBOOL": "std::int32_t",
        "BOOL": "std::int32_t", "INT": "std::int32_t", "LONG": "std::int32_t",
        "WORD": "std::uint16_t", "BYTE": "std::uint8_t", "MAX_DEVICE_IDENTIFIER_STRING": "512",
    }
    all_headers = "\n".join(headers.values())
    for name in TYPES:
        match = re.search(r"typedef\s+struct\s+_?" + name + r"\s*\{([\s\S]*?)\}\s*" + name + r"\b[^;]*;", all_headers)
        if not match:
            raise ValueError("missing SDK interface declaration " + name)
        body = match[1]
        body = re.sub(r"/\*[\s\S]*?\*/", "", body)
        for old, new in replacements.items():
            body = re.sub(r"\b" + old + r"\b", new, body)
        output += ["struct " + name + " {" + body + "};"]
        expected = 1100 if name == "D3DADAPTER_IDENTIFIER9" else values_json["sizes"][name]
        output += ["static_assert(sizeof(" + name + ")==" + str(expected) + ");"]
    output += ["#pragma pack(pop)"]
    for name, value in values_json["constants"].items():
        output += ["inline constexpr std::uint32_t " + name + "=" + hex(value) + "u;"]
    for name, (a, b, cc, *tail) in values_json["guids"].items():
        output += ["inline constexpr GUID " + name + "={" + f"{a}u,{b}u,{cc}u," + "{" + ",".join(str(x) for x in tail) + "}};"]
    output += [
        "constexpr std::uint32_t D3DPS_VERSION(unsigned major,unsigned minor){return 0xffff0000u|(major<<8)|minor;}",
        "constexpr std::uint32_t D3DVS_VERSION(unsigned major,unsigned minor){return 0xfffe0000u|(major<<8)|minor;}",
        "inline constexpr HRESULT S_OK=0,E_FAIL=std::int32_t(0x80004005u),E_NOINTERFACE=std::int32_t(0x80004002u),E_OUTOFMEMORY=std::int32_t(0x8007000eu);",
        "}",
    ]
    with (OUT / "source_abi.hpp").open("w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(output) + "\n")
    print(f"Generated {OUT / 'source_abi.hpp'} with {len(names)} constants and {len(guids)} GUIDs.")

if __name__ == "__main__":
    main()
