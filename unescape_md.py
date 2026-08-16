#!/usr/bin/env python3
"""
unescape_md.py — 리치텍스트 에디터를 거치면서 붙은 마크다운 이스케이프(\\) 제거

사용법:
    python3 unescape_md.py README.md          # 덮어쓰기 (README.md.bak 백업 생성)
    python3 unescape_md.py README.md -o out.md
"""
import argparse
import re
import shutil
import sys

# 마크다운이 이스케이프 대상으로 삼는 문자들
PUNCT = r"\\`*_{}\[\]()#+\-.!|~<>\""


def unescape(text: str) -> str:
    # 1) 이중 백슬래시를 먼저 되돌린다  (status\\G -> status\G,  줄끝 \\ -> \)
    text = text.replace("\\\\", "\\")
    # 2) 구두점 앞의 백슬래시만 제거한다.
    #    \G(문자), 줄끝 \(줄바꿈)는 매치되지 않으므로 그대로 살아남는다.
    text = re.sub(r"\\([" + PUNCT + r"])", r"\1", text)
    # 3) 표 구분자 복원: |a|b| -> | a | b |  (가독성용, 렌더링 결과는 동일)
    out = []
    for line in text.split("\n"):
        if line.startswith("|") and line.endswith("|") and line.count("|") >= 3:
            cells = line.split("|")[1:-1]
            if all(set(c) <= set("-: ") for c in cells):        # 구분 행
                out.append("|" + "|".join("-" for _ in cells) + "|")
            else:
                out.append("| " + " | ".join(c.strip() for c in cells) + " |")
        else:
            out.append(line)
    return "\n".join(out)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("path")
    ap.add_argument("-o", "--output")
    args = ap.parse_args()

    src = open(args.path, encoding="utf-8").read()
    dst = unescape(src)

    removed = src.count("\\") - dst.count("\\")
    if args.output:
        open(args.output, "w", encoding="utf-8").write(dst)
        print(f"{args.path} -> {args.output}  (백슬래시 {removed}개 제거)")
    else:
        shutil.copy(args.path, args.path + ".bak")
        open(args.path, "w", encoding="utf-8").write(dst)
        print(f"{args.path} 정리 완료  (백슬래시 {removed}개 제거, 원본은 .bak)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
