#!/usr/bin/env bash
# Ключ Claude API (агентский поиск, `ClaudeAgentResponder`) — во все копии APIKeys.swift:
# основная папка, _secrets и worktree'ы в .claude/worktrees. Ключ спрашивает скрытым вводом
# и на экран не выводит, затем проверяет его у сервиса (запрос списка моделей, бесплатный).
#
#     ./scripts/set-claude-key.sh          # вписать или заменить ключ
#     ./scripts/set-claude-key.sh --init   # только добавить пустое поле там, где его нет
#
# Пустой ввод — выход без изменений. `--init` нужен после появления поля в шаблоне:
# без поля `claude` копия APIKeys.swift перестаёт собираться.
# Свои файлы для проверки скрипта — аргументами: ./scripts/set-claude-key.sh a.swift b.swift
set -euo pipefail

cd "$(dirname "$0")/.."
# Корень основной папки — и из worktree: общий .git лежит в ней.
MAIN="$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")"

INIT=0
if [[ "${1:-}" == "--init" ]]; then
    INIT=1
    shift
fi

if [[ $# -gt 0 ]]; then
    TARGETS=("$@")
else
    TARGETS=("$MAIN/PlusProtoApp/APIKeys.swift" "$MAIN/_secrets/APIKeys.swift")
    for f in "$MAIN"/.claude/worktrees/*/PlusProtoApp/APIKeys.swift; do
        [[ -f "$f" ]] && TARGETS+=("$f")
    done
fi

KEY=""
if [[ $INIT -eq 0 ]]; then
    read -r -s -p "Ключ Claude (ввод скрыт): " KEY; echo
    if [[ -z "$KEY" ]]; then
        echo "Пусто — ничего не меняю."
        exit 0
    fi
    [[ "$KEY" =~ ^sk-ant-[A-Za-z0-9_-]{20,}$ ]] || {
        echo "  ✗ Не похоже на ключ Claude: он начинается с sk-ant- и состоит из латиницы, цифр, дефиса и подчёркивания" >&2
        exit 1
    }
fi

echo "▸ Вписываю в APIKeys.swift"
# Ключ — через окружение, а не аргументом: аргументы видны в списке процессов.
CLAUDE_KEY="$KEY" CLAUDE_INIT="$INIT" python3 -I - "${TARGETS[@]}" <<'PY'
import os, re, sys

key = os.environ["CLAUDE_KEY"]
init = os.environ["CLAUDE_INIT"] == "1"
field = (
    "\n    /// Claude API — агентский поиск (режим поля «Алиса», docs/AGENT_SEARCH.md).\n"
    "    /// Пусто — агент отвечает заготовками. Вписать ключ — `./scripts/set-claude-key.sh`.\n"
    '    static let claude = "' + key + '"\n'
)
pattern = re.compile(r'(static let claude = ")[^"]*(")')

for path in sys.argv[1:]:
    try:
        source = open(path).read()
    except FileNotFoundError:
        print("  – нет файла: " + path)
        continue
    if "static let claude" in source:
        if init:
            print("  = поле уже есть: " + path)
            continue
        updated, count = pattern.subn(lambda m: m.group(1) + key + m.group(2), source, count=1)
        if count == 0:
            print("  ✗ не разобрал поле claude, поправь руками: " + path)
            continue
    else:
        head, brace, _ = source.rpartition("}")
        if not brace:
            print("  ✗ не нашёл конец enum APIKeys: " + path)
            continue
        updated = head.rstrip("\n") + "\n" + field + "}\n"
    open(path, "w").write(updated)
    print("  ✓ " + path)
PY

if [[ $INIT -eq 1 ]]; then
    exit 0
fi

echo "▸ Проверяю ключ у сервиса"
# Заголовки — через stdin, а не аргументами curl: аргументы видны в списке процессов.
code="$(printf 'x-api-key: %s\nanthropic-version: 2026-10-21\n' "$KEY" \
    | curl -s -m 15 -o /dev/null -w '%{http_code}' -H @- "https://api.anthropic.com/v1/models?limit=1" || true)"
case "$code" in
    200) echo "  ✓ ключ принят" ;;
    401) echo "  ✗ ключ не принят (HTTP 401) — проверь, что он скопирован целиком" ;;
    *)   echo "  ✗ сервис ответил HTTP $code — ключ вписан, но проверить его не удалось" ;;
esac

echo
echo "Готово. Пересобери приложение — ключ вшивается при сборке."
