#!/bin/sh
set -e

# Глобальные переменные для PID
UPDATE_PID=""
PROXY_PID=""

# Функция для graceful shutdown
cleanup() {
    echo ""
    echo "🛑 Initiating graceful shutdown..."

    # Останавливаем процесс обновления
    if [ -n "$UPDATE_PID" ]; then
        kill $UPDATE_PID 2>/dev/null || true
        wait $UPDATE_PID 2>/dev/null || true
        echo "✅ Background updater stopped"
    fi

    # Останавливаем основной процесс
    if [ -n "$PROXY_PID" ]; then
        kill $PROXY_PID 2>/dev/null || true
        wait $PROXY_PID 2>/dev/null || true
        echo "✅ MTProxy stopped"
    fi

    echo "✅ Shutdown complete"
    exit 0
}

# Перехватываем сигналы остановки (SIGINT, SIGTERM)
trap cleanup INT TERM QUIT

# Автогенерация секрет, если не задан
if [ -z "${SECRET}" ]; then
    echo "❌ ERROR: SECRET is not set in .env file!"
    exit 1
fi

# Формируем клиентский секрет с префиксом dd (как в инструкции)
CLIENT_SECRET="dd${SECRET}"

# Проверка SERVER_HOST
if [ -z "$SERVER_HOST" ]; then
    echo "❌ SERVER_HOST is not set in .env file!"
    echo "Please add SERVER_HOST=your_server_ip_or_domain to .env"
    exit 1
fi
echo "🌐 Using SERVER_HOST: $SERVER_HOST"

if [ -z "$DOCKER_NETWORK" ]; then
    echo "❌ ERROR: DOCKER_NETWORK is not set in .env file!"
    exit 1
fi
echo "🌐 Using DOCKER_NETWORK: $DOCKER_NETWORK"

# Функция для фонового обновления конфигурации
update_config() {
    while true; do
        echo "🔄 Updating Telegram configuration..."
        if curl -fsSL https://core.telegram.org/getProxySecret \
                -o /opt/mtproxy/data/proxy-secret.new 2>/dev/null; then
            mv /opt/mtproxy/data/proxy-secret.new /opt/mtproxy/data/proxy-secret
            echo "✅ Proxy secret updated at: $(date)"
        else
            echo "⚠️ Failed to update proxy secret"
        fi

        if curl -fsSL https://core.telegram.org/getProxyConfig \
                -o /opt/mtproxy/data/proxy-multi.conf.new 2>/dev/null; then
            mv /opt/mtproxy/data/proxy-multi.conf.new /opt/mtproxy/data/proxy-multi.conf
            echo "✅ Proxy config updated at: $(date)"
        else
            echo "⚠️ Failed to update proxy config"
        fi

        echo "📅 Next update in 24 hours"
        sleep 86400  # Обновляем раз в 24 часа
    done
}

# Запускаем фоновый процесс обновления
update_config &
UPDATE_PID=$!
echo "🔄 Background updater started (PID: $UPDATE_PID)"

echo ""
echo "=========================================="
echo "✅ MTProxy is running!"
echo "=========================================="
echo "📱 Connection link (save this):"
echo "https://t.me/proxy?server=${SERVER_HOST}&port=${SERVER_PORT}&secret=${CLIENT_SECRET}"
echo ""
echo "📊 Stats: http://localhost:8888/stats"
echo "🔄 Config updated at: $(date)"
echo "=========================================="
echo ""

# Запускаем прокси (без exec, чтобы сохранить PID)
# -u 1000: UID пользователя mtproxy
# -p 8888: порт статистики
# -H 443: ВНУТРЕННИЙ порт контейнера (всегда 443)
# -S ${SECRET}: базовый секрет (БЕЗ префикса dd)
# -M 1: один worker (достаточно для личного использования)
/opt/mtproxy/objs/bin/mtproto-proxy \
    -u 1000 \
    -p 8888 \
    -H 443 \
    -S ${SECRET} \
    --aes-pwd /opt/mtproxy/data/proxy-secret /opt/mtproxy/data/proxy-multi.conf \
    -M 1 \
    --nat-info "${DOCKER_NETWORK}:${SERVER_HOST}" &
PROXY_PID=$!
echo "🚀 MTProxy started (PID: $PROXY_PID)"

# Ожидаем завершения прокси
wait $PROXY_PID
EXIT_CODE=$?

# Если прокси завершился сам (без сигнала)
if [ $EXIT_CODE -ne 0 ]; then
    echo "❌ MTProxy exited with code $EXIT_CODE"
fi

# Вызываем cleanup для остановки updater'а
cleanup