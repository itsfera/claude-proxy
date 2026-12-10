#!/bin/bash
# Заменяет бинарник claude в папках расширения VS Code на симлинк к /usr/bin/claude

TARGET="/usr/bin/claude"
GLOB="/home/bitrix/.vscode-server/extensions/anthropic.claude-code-*/resources/native-binary"

if [ ! -x "$TARGET" ]; then
    echo "ОШИБКА: $TARGET не найден или не исполняемый" >&2
    exit 1
fi

shopt -s nullglob
dirs=($GLOB)

if [ ${#dirs[@]} -eq 0 ]; then
    echo "Папки по маске не найдены: $GLOB"
    exit 0
fi

for dir in "${dirs[@]}"; do
    file="$dir/claude"

    # уже правильный симлинк — пропускаем
    if [ -L "$file" ] && [ "$(readlink "$file")" = "$TARGET" ]; then
        echo "OK (уже симлинк): $file"
        continue
    fi

    # есть что заменять (файл или другой симлинк) — удаляем, иначе просто создадим
    if [ -e "$file" ] || [ -L "$file" ]; then
        rm -f "$file" || { echo "ОШИБКА: не удалось удалить $file" >&2; continue; }
    fi

    if ln -s "$TARGET" "$file"; then
        echo "ЗАМЕНЕНО: $file -> $TARGET"
    else
        echo "ОШИБКА: не удалось создать симлинк $file" >&2
    fi
done
