#!/bin/sh
# Run from the expanded server package. Leave a configured .env in place during updates.
set -eu
cd "$(dirname "$0")"
umask 077
case "$(uname -m)" in
    x86_64|amd64) ;;
    *) echo "This bundle requires Linux x86_64 (amd64)." >&2; exit 2 ;;
esac
docker compose version >/dev/null
docker info >/dev/null
sha256sum -c image.sha256
if [ ! -e .env ]; then
    pass=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
    [ "${#pass}" -eq 32 ] || exit 3
    ( set -C; printf 'BLUEWAKE_PASSWORD=%s\n' "$pass" > .env )
    unset pass
    echo "已生成房间口令，请在宝塔文件管理中查看本目录的 .env 文件。"
fi
unset BLUEWAKE_PASSWORD
project() {
    docker compose -p bluewake --env-file .env -f docker-compose.yml "$@"
}
project config -q
docker load -i bluewake-server.tar
project up -d
id=$(project ps -q bluewake)
for i in 1 2 3 4 5 6 7 8 9 10; do
    if [ -n "$id" ] && [ "$(docker inspect -f '{{.State.Health.Status}}' "$id")" = healthy ]; then
        echo "碧海归航服务端已监听 UDP。请在面板确认端口映射并放行对应 UDP 端口。"
        exit 0
    fi
    sleep 2
    id=$(project ps -q bluewake)
done
echo "未检测到 UDP 监听，请检查服务器日志、端口与 .env 口令长度。" >&2
project logs --tail=15 bluewake
exit 1
