#!/bin/sh
# Furnace 07 v1.0.1, Securifi Almond 3 with Routy 1.1.11 or 1.2.11. BusyBox ash.
set -eu
umask 077

url='https://raw.githubusercontent.com/SoaQa/almond3-furnace07/ca3017024816d9c82d07451bea35ffeaaa470a10/packages/almond3-furnace07-1.0.1-r1.apk'
release='https://github.com/SoaQa/almond3-furnace07/releases/download/v1.0.1/almond3-furnace07-1.0.1-r1.apk'
sha='6d6d8c8895c5763b3def2c399532db17b7a5ed497e1f89da5c4b0891c6fe57ca'
service=/etc/init.d/furnace07
stock=/etc/init.d/almond3s-lcd

fail() { printf 'Furnace 07: %s\n' "$*" >&2; exit 1; }

is_routy() {
    awk '/[?]v=v1[.][12][.]11([^0-9a-zA-Z_.+-]|$)/ { n++ } END { exit !(n>=2) }'
}

check_router() {
    [ "$(id -u)" = 0 ] || fail 'Запусти команду от root на самом роутере.'
    [ "$(cat /tmp/sysinfo/board_name 2>/dev/null)" = securifi,almond-3 ] ||
        fail 'Поддерживается только Securifi Almond 3.'
    [ "$(uname -r)" = 6.12.112 ] || fail 'Нужно ядро 6.12.112 из Routy 1.1.11 или 1.2.11.'
    for tool in wget apk sha256sum mktemp awk df; do
        command -v "$tool" >/dev/null || fail "Не найдена команда $tool."
    done
    if [ -r /www/routy/index.html ]; then
        is_routy </www/routy/index.html
    elif [ -r /www/routy/panel.html ]; then
        is_routy </www/routy/panel.html
    else
        wget -q -T 5 -O - http://127.0.0.1/routy/index.html | is_routy
    fi || fail 'Не удалось подтвердить Routy 1.1.11 или 1.2.11.'
    # OpenWrt sets its package architecture in /etc/apk/arch.
    # apk --print-arch can return the generic build target (mipsel).
    if [ -r /etc/apk/arch ]; then
        arch=$(cat /etc/apk/arch)
    else
        arch=$(apk --print-arch)
    fi
    [ "$arch" = mipsel_24kc ] || fail 'Нужна архитектура mipsel_24kc.'
    case "$(apk --version)" in
        *'apk-tools 3.'*) ;;
        *) fail 'Требуется пакетный менеджер APK v3.' ;;
    esac
    if apk --no-network info -e almond3-furnace07 >/dev/null 2>&1; then
        if [ -x "$service" ] && "$service" enabled && "$service" running; then
            echo 'Furnace 07 уже установлена и работает. Изменений нет.'
            exit 0
        fi
        fail 'Пакет уже установлен. Проверь /etc/init.d/furnace07 status и инструкцию на GitHub.'
    fi
    for path in "$service" /etc/furnace07 /usr/libexec/furnace07 /usr/libexec/almond3-furnace07-apk \
        /usr/libexec/almond3-furnace07 /etc/rc.d/S99furnace07 /etc/rc.d/K08furnace07; do
        if [ -e "$path" ] || [ -L "$path" ]; then
            fail "Найдена другая установка ($path). Она сохранена."
        fi
    done
    [ -c /dev/lcd ] && [ -w /sys/class/leds/white:power/brightness ] &&
        [ "$(cat /sys/class/leds/white:power/max_brightness)" = 1 ] ||
        fail 'Несовместимый дисплей.'
    for file in "$stock" /usr/libexec/almond3s/screenctl /usr/bin/almond3s-lcd /sbin/uci /bin/nice; do
        [ -x "$file" ] || fail "Нет доступа к $file."
    done
    "$stock" running || fail 'Штатная служба экрана остановлена.'
    idle=$(/sbin/uci -q get almond3s.display.saver || true)
    [ "$idle" -gt 0 ] 2>/dev/null || fail 'В настройках экрана Routy выбери таймер 1 минуту.'
    pending=$(/sbin/uci -q changes almond3s) || fail 'Не удалось прочитать настройки экрана.'
    [ -z "$pending" ] || fail 'Сначала сохрани настройки экрана в Routy.'
    df -k /overlay | awk 'END { exit !($4+0 >= 14336) }' || fail 'В /overlay нужно 14 МиБ.'
    df -k /tmp | awk 'END { exit !($4+0 >= 8192) }' || fail 'В /tmp нужно 8 МиБ.'
    awk '/^MemAvailable:/ { ok=($2>=49152) } END { exit !ok }' /proc/meminfo ||
        fail 'Для загрузки и установки нужно 48 МиБ доступной ОЗУ.'
}

cleanup() {
    rm -f "$tmp/furnace07.apk"
    rmdir "$tmp"
}

main() {
    check_router
    tmp=$(mktemp -d /tmp/furnace07.XXXXXX) || fail 'Не удалось создать временную папку.'
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM
    file="$tmp/furnace07.apk"
    echo 'Загружаю Furnace 07 v1.0.1 с GitHub...'
    if ! wget -T 60 -O "$file" "$url"; then
        echo 'Прямая загрузка прервалась. Пробую GitHub Releases...'
        rm -f "$file"
        wget -T 60 -O "$file" "$release" || fail 'Не удалось скачать APK. Проверь интернет, часы и доступ к GitHub.'
    fi
    printf '%s  %s\n' "$sha" "$file" | sha256sum -c - ||
        fail 'SHA-256 не совпадает. Установка отменена.'
    # Trust applies only to this verified local APK. Do not fetch any other packages.
    apk --no-network --allow-untrusted add "$file" ||
        fail 'APK вернул ошибку. Проверь вывод выше и раздел удаления в README.'
    [ -x "$service" ] && "$service" enabled && "$service" running ||
        fail 'Не удалось подтвердить запуск службы. Проверь /etc/init.d/furnace07 status.'
    echo 'Готово. Показ с 10:00 до 22:00 по Москве.'
}

main
