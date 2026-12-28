#!/bin/sh
# Журнал диалогов агентского поиска из запущенного симулятора (docs/DEBUG.md, «Журнал
# агента»). Без аргументов печатает путь к файлу, с числом — последние N записей.
set -eu
container=$(xcrun simctl get_app_container booted com.dima.PlusProtoApp data)
file="$container/Library/Application Support/agent-journal.jsonl"
if [ ! -f "$file" ]; then
    echo "Журнала ещё нет: $file" >&2
    exit 1
fi
if [ $# -eq 0 ]; then
    echo "$file"
else
    tail -n "$1" "$file"
fi
