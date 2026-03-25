FROM alpine:3.19
LABEL authors="arezov"

# Устанавливаем зависимости для сборки и runtime
RUN apk add --no-cache \
    git \
    curl \
    gcc \
    musl-dev \
    openssl \
    openssl-dev \
    zlib-dev \
    make \
    ca-certificates \
    && update-ca-certificates

# Собираем MTProxy из исходников
WORKDIR /opt
RUN git clone https://github.com/TelegramMessenger/MTProxy.git mtproxy
WORKDIR /opt/mtproxy
RUN make

# Создаем директорию для данных
RUN mkdir -p /opt/mtproxy/data

# Скачиваем актуальные конфигурации Telegram
RUN curl -fsSL https://core.telegram.org/getProxySecret -o /opt/mtproxy/data/proxy-secret
RUN curl -fsSL https://core.telegram.org/getProxyConfig -o /opt/mtproxy/data/proxy-multi.conf

# Создаем непривилегированного пользователя
RUN adduser -D -u 1000 mtproxy && \
    chown -R mtproxy:mtproxy /opt/mtproxy

# Копируем entrypoint скрипт
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Переключаемся на непривилегированного пользователя
USER mtproxy

# Открываем порты
EXPOSE 443 8888

ENTRYPOINT ["/entrypoint.sh"]