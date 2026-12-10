#!/bin/bash
# =============================================================================
# Claude Code Setup Script for Russian VPS
# Устанавливает Claude Code, создаёт wrapper с прокси, выводит инструкции
# =============================================================================

set -e

# --- Цвета ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

info()    { echo -e "${CYAN}[INFO]${NC} $1"; }
ok()      { echo -e "${GREEN}[OK]${NC} $1"; }
warn()    { echo -e "${YELLOW}[WARN]${NC} $1"; }
error()   { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }
header()  { echo -e "\n${BOLD}${CYAN}=== $1 ===${NC}"; }

# =============================================================================
# НАСТРОЙКИ — измени под свой сервер
# =============================================================================

PROXY_HOST="213.165.71.65"        # IP сервера с tinyproxy
PROXY_PORT="8080"                  # Порт tinyproxy
PROXY_URL="http://${PROXY_HOST}:${PROXY_PORT}"

CLAUDE_WRAPPER="/usr/bin/claude"
CLAUDE_REAL="/usr/bin/claude-real"

NODE_REQUIRED=22

# =============================================================================
# 1. Проверка прав
# =============================================================================
header "Проверка окружения"

if [[ $EUID -ne 0 ]]; then
    error "Запусти скрипт от root: sudo bash $0"
fi
ok "Запущен от root"

# =============================================================================
# 2. Определяем IP и ждём добавления в tinyproxy
# =============================================================================
header "Настройка доступа через прокси"

info "Определяю внешний IP этого сервера..."
MY_IP=$(curl -4 -s --max-time 10 ifconfig.me 2>/dev/null || curl -4 -s --max-time 10 api.ipify.org 2>/dev/null)
if [[ -z "$MY_IP" ]]; then
    error "Не удалось определить внешний IP. Проверь интернет-соединение."
fi
ok "Внешний IP этого сервера: ${MY_IP}"

echo ""
echo -e "${BOLD}Перед продолжением добавь этот IP в tinyproxy на ${PROXY_HOST}.${NC}"
echo -e "${BOLD}Выполни в другом терминале:${NC}"
echo ""
echo -e "  ${YELLOW}ssh root@${PROXY_HOST}${NC}"
echo -e "  ${YELLOW}echo 'Allow ${MY_IP}' >> /root/claude-proxy/tinyproxy.conf${NC}"
echo -e "  ${YELLOW}cd /root/claude-proxy && docker compose restart${NC}"
echo ""
read -rp "Нажми Enter когда готово..."

info "Проверяю доступность прокси..."
if ! curl -s --max-time 15 -x "${PROXY_URL}" https://registry.npmjs.org > /dev/null 2>&1; then
    error "Прокси не отвечает или IP не добавлен. Проверь Allow в tinyproxy.conf и перезапусти контейнер."
fi
ok "Прокси работает, registry.npmjs.org доступен"

# =============================================================================
# 3. Проверка/установка Node.js >= 22
# =============================================================================
header "Node.js"

NODE_OK=0
if command -v node &>/dev/null; then
    NODE_MAJOR=$(node -e "process.stdout.write(process.versions.node.split('.')[0])")
    if [[ "$NODE_MAJOR" -ge "$NODE_REQUIRED" ]]; then
        ok "Node.js $(node -v) — подходит"
        NODE_OK=1
    else
        warn "Node.js $(node -v) — слишком старый, нужен v${NODE_REQUIRED}+"
    fi
fi

if [[ $NODE_OK -eq 0 ]]; then
    info "Устанавливаю Node.js ${NODE_REQUIRED} через NodeSource..."
    if command -v apt-get &>/dev/null; then
        curl -fsSL https://deb.nodesource.com/setup_${NODE_REQUIRED}.x | bash -
        apt-get install -y nodejs
    elif command -v dnf &>/dev/null; then
        curl -fsSL https://rpm.nodesource.com/setup_${NODE_REQUIRED}.x | bash -
        dnf install -y nodejs
    elif command -v yum &>/dev/null; then
        curl -fsSL https://rpm.nodesource.com/setup_${NODE_REQUIRED}.x | bash -
        yum install -y nodejs
    else
        error "Неизвестный пакетный менеджер. Установи Node.js ${NODE_REQUIRED}+ вручную."
    fi
    ok "Node.js установлен: $(node -v)"
fi

# =============================================================================
# 4. Установка Claude Code через npm (через прокси)
# =============================================================================
header "Установка Claude Code"

info "Устанавливаю @anthropic-ai/claude-code через прокси..."
npm config set proxy "${PROXY_URL}"
npm config set https-proxy "${PROXY_URL}"
npm install -g @anthropic-ai/claude-code 2>&1 | tail -5
npm config delete proxy
npm config delete https-proxy

NPM_CLAUDE=$(which claude 2>/dev/null || echo "")
if [[ -z "$NPM_CLAUDE" ]]; then
    error "claude не найден после установки. Проверь npm install."
fi
ok "Claude Code установлен: $NPM_CLAUDE"

# =============================================================================
# 5. Перемещение бинарника и создание wrapper
# =============================================================================
header "Создание wrapper"

if [[ "$NPM_CLAUDE" == "$CLAUDE_WRAPPER" ]]; then
    info "Переименовываю $CLAUDE_WRAPPER → $CLAUDE_REAL"
    mv "$CLAUDE_WRAPPER" "$CLAUDE_REAL"
elif [[ ! -f "$CLAUDE_REAL" ]]; then
    info "Копирую $NPM_CLAUDE → $CLAUDE_REAL"
    cp "$NPM_CLAUDE" "$CLAUDE_REAL"
    chmod +x "$CLAUDE_REAL"
fi
ok "Реальный бинарник: $CLAUDE_REAL"

info "Создаю wrapper $CLAUDE_WRAPPER..."
cat > "$CLAUDE_WRAPPER" <<EOF
#!/bin/bash
HTTPS_PROXY=${PROXY_URL} \\
HTTP_PROXY=${PROXY_URL} \\
NO_PROXY=${PROXY_HOST} \\
CLAUDE_STREAM_FIRST_BYTE_TIMEOUT_MS=120000 \\
API_TIMEOUT_MS=600000 \\
${CLAUDE_REAL} "\$@"
EOF

chmod +x "$CLAUDE_WRAPPER"
ok "Wrapper создан: $CLAUDE_WRAPPER"

# =============================================================================
# 6. Финальная проверка
# =============================================================================
header "Финальная проверка"

if curl -s --max-time 10 -x "${PROXY_URL}" https://api.anthropic.com > /dev/null 2>&1; then
    ok "api.anthropic.com доступен через прокси"
else
    warn "api.anthropic.com не отвечает через прокси — проверь ConnectPort в tinyproxy.conf"
fi

# =============================================================================
# 7. Итог и ручные шаги
# =============================================================================
header "Готово! Ручные шаги"

echo ""
echo -e "${BOLD}Файлы:${NC}"
echo -e "  Wrapper:   ${CLAUDE_WRAPPER}"
echo -e "  Бинарник:  ${CLAUDE_REAL}"
echo -e "  Прокси:    ${PROXY_URL}"
echo ""

echo -e "${YELLOW}1. Установи ANTHROPIC_API_KEY:${NC}"
echo ""
echo "   Разово (для теста):"
echo "   export ANTHROPIC_API_KEY='sk-ant-...'"
echo ""
echo "   Постоянно:"
echo "   echo 'export ANTHROPIC_API_KEY=\"sk-ant-...\"' >> ~/.bashrc"
echo "   source ~/.bashrc"
echo ""

echo -e "${YELLOW}2. Проверь что всё работает:${NC}"
echo ""
echo "   claude --version"
echo "   claude -p 'ping'"
echo ""

echo -e "${YELLOW}3. Если npm update сломает wrapper (перезапишет /usr/bin/claude):${NC}"
echo ""
echo "   Просто перезапусти этот скрипт, или вручную:"
echo "   mv /usr/bin/claude /usr/bin/claude-real"
echo "   cat > /usr/bin/claude <<'WRAP'"
echo "   #!/bin/bash"
echo "   HTTPS_PROXY=${PROXY_URL} \\"
echo "   HTTP_PROXY=${PROXY_URL} \\"
echo "   NO_PROXY=${PROXY_HOST} \\"
echo "   CLAUDE_STREAM_FIRST_BYTE_TIMEOUT_MS=120000 \\"
echo "   API_TIMEOUT_MS=600000 \\"
echo "   /usr/bin/claude-real \"\$@\""
echo "   WRAP"
echo "   chmod +x /usr/bin/claude"
echo ""

echo -e "${GREEN}${BOLD}Установка завершена.${NC}"
