# LLVM Project notices

The files below come from [llvm/llvm-project at llvmorg-21.1.8](https://github.com/llvm/llvm-project/tree/2078da43e25a4623cab2d0d60decddf709aaea28).
The same license files and comment blocks match byte for byte at
[22.1.8](https://github.com/llvm/llvm-project/tree/ca7933e47d3a3451d81e72ac174dcb5aa28b59d1),
[23.1.8](https://github.com/llvm/llvm-project/tree/8bd1f7f0e77138b8a5a310dd1d74e74510aa32a3),
the [LLVM 24 patch reference](https://github.com/llvm/llvm-project/tree/3cb136f98fe516e3162713bd952f6f2113af36bd)
and [upstream main on December 21, 2026](https://github.com/llvm/llvm-project/tree/0ae0c517e707ab16e432b48d1cbf8674bb43991b).

| File | Upstream paths | SHA-256 |
| --- | --- | --- |
| `llvm.txt` | `llvm/LICENSE.TXT`, `LICENSE.TXT` | `8d85c1057d742e597985c7d4e6320b015a9139385cff4cbae06ffc0ebe89afee` |
| `clang.txt` | `clang/LICENSE.TXT`, `clang-tools-extra/LICENSE.TXT`, `libc/LICENSE.TXT` | `ebcd9bbf783a73d05c53ba4d586b8d5813dcdf3bbec50265860ccc885e606f47` |
| `lld.txt` | `lld/LICENSE.TXT` | `f7891568956e34643eb6a0db1462db30820d40d7266e2a78063f2fe233ece5a0` |
| `compiler-rt.txt` | `compiler-rt/LICENSE.TXT` | `1a8f1058753f1ba890de984e48f0242a3a5c29a6a8f2ed9fd813f36985387e8d` |
| `libcxx.txt` | `libcxx/LICENSE.TXT` | `539dd7aed86e8a4f12cbdd0e6c50c189c7d74847e4fecc64ce2c6ee3a01da38b` |
| `libcxxabi.txt` | `libcxxabi/LICENSE.TXT` | `e2b35be49f7284a45b7baca8fc7b3ab7440e7902392b2528a457816b5bb2a15c` |
| `libunwind.txt` | `libunwind/LICENSE.TXT` | `b5efebcaca80879234098e52d1725e6d9eb8fb96a19fce625d39184b705f7b6d` |
| `blake3.txt` | `llvm/lib/Support/BLAKE3/LICENSE` | `6a94bedb8b707ed97f6e310d0d015ab14e0683ffa0a612b02958581b9cc9fc0e` |
| `regex.txt` | `llvm/lib/Support/COPYRIGHT.regex` | `0424e57d4303164dc59a8509c20dae0518b853692e5c2b0e98b11816fdbc97c7` |
| `support.txt` | Source paths precede each comment | `f7b69a23672c349c2a8dc5d2358295d295b47f6cffcb28d6b14aa2bfd896fb7c` |

`support.txt` preserves the Unicode, xxHash, regex and MD5 comments from
`/*` through `*/`. The two ConvertUTF files share one Unicode notice.
The regex comments include the separate `regstrlcpy.c` permission.

The runtime licenses refer to contributor lists for
[compiler-rt](https://github.com/llvm/llvm-project/blob/llvmorg-23.1.8/compiler-rt/CREDITS.TXT),
[libc++](https://github.com/llvm/llvm-project/blob/llvmorg-23.1.8/libcxx/CREDITS.TXT)
and [libc++abi](https://github.com/llvm/llvm-project/blob/llvmorg-23.1.8/libcxxabi/CREDITS.TXT).
The LLD and libunwind licenses also refer to `CREDITS.TXT`, but neither
component has that file at these revisions.
