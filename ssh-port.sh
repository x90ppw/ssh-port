#!/bin/bash
# ============================================================
# SSH 端口查询脚本
# 本机模式： bash ssh-port.sh            查这台服务器的 SSH 端口
# 远程模式： bash ssh-port.sh <IP/域名> [额外端口...]
#            从外面探测目标的 SSH 端口（只抓 SSH 横幅，不试登录）
# ============================================================

green() { echo -e "\033[32m$*\033[0m"; }
yellow(){ echo -e "\033[33m$*\033[0m"; }
red()   { echo -e "\033[31m$*\033[0m"; }

# ---------------- 远程模式 ----------------
probe_port() {
    local host=$1 port=$2 banner=""
    banner=$(timeout 5 bash -c "exec 3<>/dev/tcp/$host/$port; head -c 60 <&3" 2>/dev/null | tr -d '\r\n')
    if [[ "$banner" == SSH-* ]]; then
        green "  端口 $port ：是 SSH（$banner）"
        return 0
    fi
    return 1
}

remote_mode() {
    local host=$1; shift
    echo "探测 $host 的 SSH 端口..."
    local ports=(22 2222 22022 22222 8022 2022 443)
    # 把用户额外给的端口加到最前面
    for p in "$@"; do ports=("$p" "${ports[@]}"); done
    local found=0 seen=""
    for p in "${ports[@]}"; do
        [[ " $seen " == *" $p "* ]] && continue
        seen="$seen $p"
        if probe_port "$host" "$p"; then
            found=1
            echo ""
            green "连接命令： ssh root@$host -p $p"
        fi
    done
    [[ $found -eq 0 ]] && red "常见端口里没找到 SSH。可能改成了冷门端口，或被防火墙挡住（云厂商安全组没放行也会这样）。"
}

# ---------------- 本机模式 ----------------
local_mode() {
    local ports=""
    # 1) 生效配置（sshd -T 最准，需要 root）
    if [[ $EUID -eq 0 ]] && command -v sshd >/dev/null 2>&1; then
        ports=$(sshd -T 2>/dev/null | awk '/^port /{print $2}')
    fi
    # 2) 配置文件兜底
    if [[ -z "$ports" ]]; then
        ports=$(grep -rhiE '^\s*Port\s+' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | awk '{print $2}' | sort -u)
    fi
    # 3) 还没有就看实际监听
    if [[ -z "$ports" ]]; then
        ports=$(ss -tlnp 2>/dev/null | grep -i sshd | grep -oE ':[0-9]+ ' | tr -d ': ' | sort -u)
    fi
    [[ -z "$ports" ]] && ports="22（配置文件里没写 Port，未找到 sshd，按默认端口算）"

    echo "本机 SSH 端口："
    for p in $ports; do
        echo "  $p"
        # 实际监听确认
        if ss -tln 2>/dev/null | grep -q ":$p "; then
            echo "    监听状态： 正在监听"
        else
            yellow "    监听状态： 没在监听（sshd 可能没启动： systemctl status ssh / sshd）"
        fi
        # 防火墙提示
        if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "Status: active"; then
            ufw status 2>/dev/null | grep -qE "^$p/" && echo "    ufw：已放行" || yellow "    ufw：未见放行规则，远程可能连不上"
        fi
    done

    local ip
    ip=$(curl -s --max-time 8 https://api.ip.sb/ip 2>/dev/null || curl -s --max-time 8 https://ifconfig.me 2>/dev/null)
    if [[ -n "$ip" ]]; then
        for p in $ports; do
            p=${p%%（*}
            green "连接命令： ssh root@$ip -p $p"
        done
    fi
    yellow "提醒：云厂商控制台的安全组也要放行这个端口，本机查不到那一层。"
}

if [[ -n "${1:-}" ]]; then
    remote_mode "$@"
else
    local_mode
fi
