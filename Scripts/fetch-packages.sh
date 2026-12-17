#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

# 严格模式：任一克隆/拉取/下载失败即终止（避免「编译全绿、固件里却缺包」
# 的静默失败 —— 之前 clone 失败只是打一行日志，缺的包会被 defconfig 悄悄丢弃）。
# 注意：set -u 下第 5 个位置参数必须写 ${5:-}（下方 UPDATE_PACKAGE 已处理）。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

#安装和更新软件包
UPDATE_PACKAGE() {
	local PKG_NAME=$1
	local PKG_REPO=$2
	local PKG_BRANCH=$3
	local PKG_SPECIAL=${4:-}
	local PKG_LIST=("$PKG_NAME" ${5:-})  # 第5个参数为自定义名称列表（可省略）
	local PKG_SUBDIR=${6:-}             # sub 模式：仓库内要提取的子目录（相对仓库根）
	local REPO_NAME=${PKG_REPO#*/}
	local CLONE_DIR=$REPO_NAME
	# sub 模式用独立克隆目录：同一个 package/ 下可能已存在同名仓库目录
	# （viking 组整体克隆在 ./packages），直接 clone 会因目录非空失败。
	[[ "$PKG_SPECIAL" == "sub" ]] && CLONE_DIR="${PKG_NAME}-src"

	echo " "

	# 删除本地可能存在的不同名称的软件包
	for NAME in "${PKG_LIST[@]}"; do
		# 查找匹配的目录
		echo "Search directory: $NAME"
		local FOUND_DIRS=$(find ../feeds/luci/ ../feeds/packages/ -maxdepth 3 -type d -iname "*$NAME*" 2>/dev/null)

		# 删除找到的目录
		if [ -n "$FOUND_DIRS" ]; then
			while read -r DIR; do
				rm -rf "$DIR"
				echo "Delete directory: $DIR"
			done <<< "$FOUND_DIRS"
		else
			echo "Not found directory: $NAME"
		fi
	done

	# 克隆 GitHub 仓库
	git clone --depth=1 --single-branch --branch $PKG_BRANCH "https://github.com/$PKG_REPO.git" "$CLONE_DIR"

	# 处理克隆的仓库
	if [[ "$PKG_SPECIAL" == "pkg" ]]; then
		find ./$REPO_NAME/*/ -maxdepth 3 -type d -iname "*$PKG_NAME*" -prune -exec cp -rf {} ./ \;
		rm -rf ./$REPO_NAME/
	elif [[ "$PKG_SPECIAL" == "name" ]]; then
		mv -f $REPO_NAME $PKG_NAME
	elif [[ "$PKG_SPECIAL" == "all" ]]; then
		find ./$REPO_NAME/ -mindepth 1 -maxdepth 1 -type d -exec cp -rf {} ./ \;
		rm -rf ./$REPO_NAME/
	elif [[ "$PKG_SPECIAL" == "sub" ]]; then
		if [ ! -d "./$CLONE_DIR/$PKG_SUBDIR" ]; then
			echo "::error::sub 模式子目录不存在：$CLONE_DIR/$PKG_SUBDIR" >&2
			exit 1
		fi
		rm -rf "./$PKG_NAME"
		cp -rf "./$CLONE_DIR/$PKG_SUBDIR" "./$PKG_NAME"
		rm -rf "./$CLONE_DIR"
	fi
}

# 调用示例
# UPDATE_PACKAGE "OpenAppFilter" "destan19/OpenAppFilter" "master" "" "custom_name1 custom_name2"
# UPDATE_PACKAGE "open-app-filter" "destan19/OpenAppFilter" "master" "" "luci-app-appfilter oaf" 这样会把原有的open-app-filter，luci-app-appfilter，oaf相关组件删除，不会出现coremark错误。

# UPDATE_PACKAGE "包名" "项目地址" "项目分支" "pkg/name/all/sub，可选，pkg为提取匹配包；name为重命名；all为提取全部一级包；sub为提取指定子目录" "" "sub 模式下的子目录路径"
# 主题：默认 vantage；aurora（保留，含 config）与 argon（含配套修复）仍随固件构建，
# 需要时由 WRT_THEME 切回，其余精简
UPDATE_PACKAGE "argon" "sbwml/luci-theme-argon" "openwrt-25.12"
UPDATE_PACKAGE "aurora" "eamonxg/luci-theme-aurora" "master"
UPDATE_PACKAGE "aurora-config" "eamonxg/luci-app-aurora-config" "master"
UPDATE_PACKAGE "vantage" "anothaDev/luci-theme-vantage" "main"

# 透明代理：本脚本不取，honk 由 Scripts/fetch-packages-daeuniverse.sh 负责。
UPDATE_PACKAGE "openclash" "vernesong/OpenClash" "dev" "pkg"
UPDATE_PACKAGE "passwall" "Openwrt-Passwall/openwrt-passwall" "main" "pkg"
UPDATE_PACKAGE "passwall2" "Openwrt-Passwall/openwrt-passwall2" "main" "pkg"

# Honk eBPF 透明代理：已改为配置驱动源码包（见 Scripts/fetch-packages-honk.sh）。
# 与仓库其他 Rust 后端一致：build-honk-prebuilt.sh 在 runner 侧用 rustup
# 官方 SDK + Zig + bpf-linker 源码交叉编译，产物回填 package/honk/files；
# buildroot 的 Build/Compile 只消费产物、不调 OpenWrt rust/host 编译 Rust。
# 包本身仍由 defconfig + apk 解析依赖；不再走首启 APK 安装。

# ===== Tailscale 前端：改用 feed 自带的 luci-app-tailscale-community =====
# （自用定制，2026-12-17）
# 原先这里 clone 了 asvow/luci-app-tailscale（UPDATE_PACKAGE "luci-app-tailscale"），
# 该前端已停止维护；其替代品 luci-app-tailscale-community 早已被 openwrt/luci 与
# immortalwrt/luci（本仓库构建源 feeds 的 luci 就是它）收录，维护活跃。
# 换成 community 后有两个必须的改动：
#   1) 不能再出现 UPDATE_PACKAGE "luci-app-tailscale"：它的清理循环用
#      `find ../feeds/luci ... -iname "*luci-app-tailscale*"`，会把 feed 里的
#      luci-app-tailscale-community 目录一并 rm -rf 掉，符号在 .config 里直接消失；
#   2) 不再让后端让出 /etc/init.d/tailscale 与 /etc/config/tailscale：
#      community 是纯 LuCI 前端（tailscale-settings、ucode、js），不含这两个
#      文件，不会与 tailscale 后端重叠。对应的 /files 删除 hack 撤销见
#      Scripts/prepare-package-extras.sh。

#UPDATE_PACKAGE "athena-led" "unraveloop/JDC-AX6600-Athena-LED-Controller" "main"

# ===== Bandix Plus 多网口流量监控（仅 H5000M 机型）=====
#
# 符号写在自用配置 Config/H5000M-WIFI-YES-NETMONITOR.txt（机型专属段），
# 所以这里也只在 H5000M 下取包：AP3000M / X86 / NetWiz 变体不需要它，
# 少克隆一个仓库，package/ 树里也不会多出用不上的包。
#
# 后端 bandix-plus 来自 timsaya/openwrt-bandix-plus，包体是**预编译二进制**：按
# RUSTC_TARGET_ARCH（aarch64 → aarch64-unknown-linux-musl）从 GitHub Releases 下载，
# hash 按 ARCH 分支写在 Makefile 里；运行期依赖内核 BPF（generic 内核已开
# CONFIG_BPF_SYSCALL / BPF_JIT）。仓库根目录是 openwrt-bandix-plus/，故用 name
# 模式重命名后提取。
#
# 前端仓库根目录与包目录同名（luci-app-bandix-plus/luci-app-bandix-plus），
# UPDATE_PACKAGE 的 pkg/name/all 三种模式都会因同名目录互相覆盖（复制进自身后
# 再被整体删除），因此手工提取；目录名必须保持 luci-app-bandix-plus，luci.mk
# 以目录名作为包名。
case "${WRT_CONFIG:-}" in
H5000M*)
	UPDATE_PACKAGE "bandix-plus" "timsaya/openwrt-bandix-plus" "main" "name"

	rm -rf ./luci-app-bandix-plus ./bandix-plus-luci
	git clone --depth=1 --single-branch --branch main https://github.com/timsaya/luci-app-bandix-plus.git ./bandix-plus-luci
	cp -rf ./bandix-plus-luci/luci-app-bandix-plus ./luci-app-bandix-plus
	rm -rf ./bandix-plus-luci
	;;
esac

# ===== OpenAppFilter（OAF，家长控制 / 应用过滤，仅 H5000M 机型）=====
# 符号同样写在自用配置 Config/H5000M-WIFI-YES-NETMONITOR.txt，取包也只在 H5000M 下执行。
#
# 上游 destan19/OpenAppFilter 的 master 是「三包同仓」，根目录下三个一级目录
# 各自带 Makefile：
#   oaf/              → KernelPackage oaf  → 固件内包名 kmod-oaf
#                       （netfilter 模块：自建连接表 + NF_INET_FORWARD hook，不走
#                        iptables 规则，因此不依赖 fw4/nftables 的规则链；
#                        DEPENDS kmod-nf-conntrack + kmod-nf-reject）
#   open-app-filter/  → Package appfilter （用户态 oafd + init.d + feature.bin 特征库）
#   luci-app-oaf/     → Package luci-app-oaf（Lua/CBI 前端）
#
# 与 feed 的冲突（关键）：immortalwrt/packages 里已有 net/open-app-filter，是旧
# 快照，其单文件 Makefile 同样定义了 appfilter 与 kmod-oaf 两个包名。两套同名包
# 共存会让 OpenWrt 报 Duplicate package name，并在 make defconfig 阶段把整组符号
# 连同依赖一起丢掉 —— 表现为「构建全绿、固件里既没有界面也没有 oafd」。因此必须
# 先清 feed：
#   1. 删 ../feeds/packages/net/open-app-filter（旧版源码目录）；
#   2. 删 ./feeds/packages/open-app-filter（scripts/feeds install 生成的符号链接，
#      删源后悬空）。
# 不能改用 UPDATE_PACKAGE 的 pkg/name/all 模式：仓库根目录名（OpenAppFilter）与
# 三个包目录名互不相同，all 模式在目标目录已存在时会把目录复制进自身（oaf/oaf），
# 难以幂等复用。
INSTALL_OPENAPPFILTER() {
	local REPO="./OpenAppFilter"

	# 1) 清 feed 旧版 + 悬空链接
	rm -rf ../feeds/packages/net/open-app-filter
	rm -rf ./feeds/packages/open-app-filter ./feeds/luci/luci-app-oaf

	# 2) 清上次导入残留（保证 cp 不会复制进自身）
	rm -rf "$REPO" ./oaf ./open-app-filter ./luci-app-oaf

	# 3) 克隆上游并平铺三个一级包目录（set -e 下 clone 失败直接终止，不静默缺包）
	git clone --depth=1 --single-branch --branch master \
		https://github.com/destan19/OpenAppFilter.git "$REPO"
	cp -rf "$REPO/oaf" "$REPO/open-app-filter" "$REPO/luci-app-oaf" ./
	rm -rf "$REPO"

	echo "OpenAppFilter: oaf(kmod-oaf) / open-app-filter(appfilter) / luci-app-oaf 已就位"
}

case "${WRT_CONFIG:-}" in
H5000M*) INSTALL_OPENAPPFILTER ;;
esac

# ===== kiri 容器引擎（openwrt-kiri，仅 H5000M 自用配置）=====
# 符号写在 Config/H5000M-WIFI-YES-NETMONITOR.txt；取包只在 WRT_CONFIG 含
# NETMONITOR 时执行，其它机型 / 变体的 package/ 树里不会多出这两个包。
#
# 包来源：https://github.com/SSkong/openwrt-kiri
#   kiri/          —— 引擎（procd 服务 / UCI 默认值 / daemon.json 生成器 / fw4 规则）
#   luci-app-kiri/ —— LuCI JS 前端 + rpcd ucode 后端（纯文本，无编译）
#
# 引擎本体**不从源码编译**。上游 kiri/Makefile 声明 PKG_BUILD_DEPENDS:=rust/host，
# 靠 cargo 交叉编译，首次构建 2~2.5 小时；这里改为下载 kiri 官方 release 的
# statically linked aarch64 musl 完整版 deb（kiri 0.3.2，不是 kiri-lite）：
#   /usr/bin/{kiri,kiri-init,kiri-forge}           引擎
#   /usr/libexec/kiri/bin/docker                   上游配套 docker CLI（29.9.2）
#   /usr/libexec/kiri/docker                       docker wrapper（注入 kiri socket）
#   /usr/libexec/kiri/cli-plugins/{docker-compose,docker-buildx}
#                                                  compose v5.8.0 / buildx v0.38.1
# 不再额外依赖 OpenWrt feed 的 docker / docker-compose 包（上游内置版本更完整，
# 且包含 feed 里没有的 buildx）。包定义与文件摆放见 Scripts/kiri/Makefile。
#
# 覆盖 Makefile 必须在 cp 之后：clone 下来的 kiri/Makefile 是上游的 rust 版本。
INSTALL_KIRI() {
	local VER="0.3.2"
	local REPO="/tmp/openwrt-kiri-src"
	local DEB="/tmp/kiri_${VER}_arm64.deb"
	local EXTRACT="/tmp/kiri-extract"
	local URL="https://github.com/libracoder/kiri/releases/download/v${VER}/kiri_${VER}_arm64.deb"
	local SHA="35e452e16d2add3ef14de451c951790e4481a388f6fbbf58bfb082dd8c3d4612"

	echo " "
	echo "===== kiri ${VER}（完整版：预编译静态引擎 + 内置 docker CLI/Compose/buildx）====="

	# 1) 取包骨架：上游两个包目录 + files/（init/config/ucode/nftables）
	rm -rf "$REPO" ./kiri ./luci-app-kiri
	git clone --depth=1 --single-branch --branch main \
		https://github.com/SSkong/openwrt-kiri.git "$REPO"
	cp -rf "$REPO/kiri" "$REPO/luci-app-kiri" ./
	rm -rf "$REPO"

	# 2) 换成预编译版包定义（上游那份会拉 rust/host）
	cp -f "${SCRIPT_DIR}/kiri/Makefile" ./kiri/Makefile

	# 2b) 打包时把 UCI 默认值 enabled '0' 改成 '1'
	#     上游默认关闭引擎：服务虽然被 postinst enable 进 rc.d，但
	#     /etc/init.d/kiri 的 start_service() 读到 enabled=0 就直接 return，
	#     连日志都不留一行。结果是刷完固件后 LuCI 的 kiri 页面直接报
	#     「引擎未运行：cannot connect to Kiri socket」，用户必须自己去
	#     设置页勾一次启用 —— 本仓库既然已经用 kiri-datadir 把 data_root
	#     准备成真实 f2fs 挂载点，就没有理由再默认关着。
	#     改 conffile 而不是 uci-defaults：升级保留配置时用户的开关选择
	#     不会被重新覆盖（uci-defaults 每次 sysupgrade 都会再跑一遍）。
	sed -i "s/^\([[:space:]]*option[[:space:]]\{1,\}enabled[[:space:]]\{1,\}\)'0'/\1'1'/" \
		./kiri/files/kiri.config
	grep -q "option enabled '1'" ./kiri/files/kiri.config || {
		echo "::error::kiri/files/kiri.config 里没有把 enabled 改成 1（上游文本可能已变）"
		grep -n "enabled" ./kiri/files/kiri.config
		exit 1
	}
	echo "kiri: 默认启用引擎（enabled '1'）"

	# 3) 下载完整版 deb 并解包到 ./kiri/local/（Makefile 从这里 install）
	rm -rf "$DEB" "$EXTRACT"
	curl -fL --retry 3 --retry-delay 2 --max-time 600 -o "$DEB" "$URL"

	local GOT
	GOT=$(sha256sum "$DEB" | awk '{print $1}')
	if [ "$GOT" != "$SHA" ]; then
		echo "::error::kiri 完整版校验失败：期望 $SHA，实得 $GOT"
		exit 1
	fi

	mkdir -p "$EXTRACT"
	( cd "$EXTRACT" && ar x "$DEB" && \
		if [ -f data.tar.zst ]; then \
			tar --zstd -xf data.tar.zst || tar -I zstd -xf data.tar.zst; \
		elif [ -f data.tar.xz ]; then \
			tar -xJf data.tar.xz; \
		else \
			tar -xzf data.tar.gz; \
		fi )
	rm -rf ./kiri/local
	mkdir -p ./kiri/local
	cp -a "$EXTRACT/usr" ./kiri/local/
	chmod +x ./kiri/local/usr/bin/kiri ./kiri/local/usr/bin/kiri-init ./kiri/local/usr/bin/kiri-forge \
		./kiri/local/usr/libexec/kiri/bin/docker ./kiri/local/usr/libexec/kiri/docker \
		./kiri/local/usr/libexec/kiri/cli-plugins/docker-compose \
		./kiri/local/usr/libexec/kiri/cli-plugins/docker-buildx
	rm -rf "$DEB" "$EXTRACT"

	# 4) 自用定制脚本：data_root 的 bind 挂载（H5000M 没有独立数据盘）
	mkdir -p ./kiri/local/etc/init.d ./kiri/local/etc/uci-defaults
	cp -f "${SCRIPT_DIR}/kiri/kiri-datadir" ./kiri/local/etc/init.d/kiri-datadir
	cp -f "${SCRIPT_DIR}/kiri/99-kiri-datadir" ./kiri/local/etc/uci-defaults/99-kiri-datadir
	chmod 755 ./kiri/local/etc/init.d/kiri-datadir ./kiri/local/etc/uci-defaults/99-kiri-datadir

	# 5) 自用定制脚本：socket 软链（/var/run/docker.sock 是 tmpfs，每次开机重建）
	#    与 buildx builder 初始化。docker CLI 本身的 DOCKER_HOST 注入和自动补全
	#    不在这里做：完整版自带 /usr/bin/docker wrapper（/usr/libexec/kiri/docker）。
	mkdir -p ./kiri/local/etc/init.d
	cp -f "${SCRIPT_DIR}/kiri/kiri-docker-sock" ./kiri/local/etc/init.d/kiri-docker-sock
	chmod 755 ./kiri/local/etc/init.d/kiri-docker-sock

	for b in kiri kiri-init kiri-forge; do
		[ -x "./kiri/local/usr/bin/$b" ] || {
			echo "::error::kiri 二进制 $b 未解出，预编译包会缺件"
			exit 1
		}
	done
	for f in usr/libexec/kiri/bin/docker usr/libexec/kiri/docker \
		usr/libexec/kiri/cli-plugins/docker-compose usr/libexec/kiri/cli-plugins/docker-buildx; do
		[ -f "./kiri/local/$f" ] || {
			echo "::error::kiri 完整版缺少内置文件 $f（上游包结构可能已变）"
			exit 1
		}
	done
	echo "kiri: 完整版（引擎 + docker CLI/Compose/buildx）已就位（$(du -sh ./kiri/local | cut -f1)）"
}

case "${WRT_CONFIG:-}" in
*NETMONITOR*)
	INSTALL_KIRI
	;;
esac

UPDATE_PACKAGE "ddns-go" "sirpdboy/luci-app-ddns-go" "main"
UPDATE_PACKAGE "diskman" "sbwml/luci-app-diskman" "main"
UPDATE_PACKAGE "diskmanager" "4IceG/luci-app-mini-diskmanager" "main"
UPDATE_PACKAGE "easytier" "EasyTier/luci-app-easytier" "main"
UPDATE_PACKAGE "mosdns" "sbwml/luci-app-mosdns" "v5" "" "v2dat"
UPDATE_PACKAGE "netspeedtest" "sirpdboy/netspeedtest" "main" "" "homebox ookla-speedtest"
UPDATE_PACKAGE "netwizard" "sirpdboy/luci-app-netwizard" "main"
UPDATE_PACKAGE "openlist2" "sbwml/luci-app-openlist2" "main"
UPDATE_PACKAGE "partexp" "sirpdboy/luci-app-partexp" "main"
UPDATE_PACKAGE "qbittorrent" "sbwml/luci-app-qbittorrent" "master" "" "qt6base qt6tools rblibtorrent"

# ===== MT 模式（MT_MODE）：独立插件配置层 =====
# 允许值：空 / MT5700 / MT5700M；非法值直接终止。
# 空  —— 不克隆、不折叠任何 MT 插件
# MT5700  —— 仅 luci-app-mt5700（单包自含 Rust 后端）
# MT5700M —— luci-app-mt5700m（需 FOLD）+ QModem feed（sms-tool_q / ubus-at-daemon）
MT_MODE="${MT_MODE:-}"
echo " "
echo "===== MT_MODE=${MT_MODE:-（空）} ====="
case "$MT_MODE" in
	""|MT5700|MT5700M) ;;
	*)
		echo "::error::非法 MT_MODE='$MT_MODE'（仅允许空 / MT5700 / MT5700M），终止 CI"
		exit 1
		;;
esac

# QModem feed 仅 MT5700M 需要（提供 sms-tool_q / ubus-at-daemon）
if [ "$MT_MODE" = "MT5700M" ]; then
	UPDATE_PACKAGE "qmodem" "FUjr/QModem" "main"

	# QModem 包共用 version.mk 的 QMODEM_VERSION（当前上游发布 "3.4.0-rc.3"）。
	# OpenWrt 新版 apk 打包器不接受 `-rc.N`：版本串被拼成 "3.4.0-rc.3-rN" 后，
	# apk mkpkg 报 "package version is invalid"（Error 99），阻断整个固件构建
	# （sms-tool_q 今日三连发全灭即此因）。这里在克隆后把 X.Y.Z-rc.N 改写为
	# apk 合法的 X.Y.Z_rcN；QModem 各包源码均内嵌仓库 src/，无版本化下载依赖，
	# 改写只影响包版本元数据。若上游已改为合法版本，本规则自动跳过。
	FIX_QMODEM_VERSION() {
		local VER_FILE="./QModem/version.mk"
		[ -f "$VER_FILE" ] || { echo "qmodem: version.mk not found, skip"; return 0; }
		if grep -qE '^QMODEM_VERSION:=[0-9]+\.[0-9]+\.[0-9]+-rc\.[0-9]+$' "$VER_FILE"; then
			sed -i -E 's/^(QMODEM_VERSION:=)([0-9]+\.[0-9]+\.[0-9]+)-rc\.([0-9]+)$/\1\2_rc\3/' "$VER_FILE"
			echo "qmodem: QMODEM_VERSION sanitized to $(grep -E '^QMODEM_VERSION:=' "$VER_FILE")"
		else
			echo "qmodem: QMODEM_VERSION already apk-valid, no change"
		fi
	}
	FIX_QMODEM_VERSION
fi
UPDATE_PACKAGE "quickfile" "sbwml/luci-app-quickfile" "main"
UPDATE_PACKAGE "timecontrol" "sirpdboy/luci-app-timecontrol" "main"
# sing-box 已从清单移除：它只服务 homeproxy，而 homeproxy 已被 honk 替换
# （honk 自带核心，不用 sing-box）。留着会白编一个 ~30MB 的二进制进固件。
UPDATE_PACKAGE "viking" "VIKINGYFY/packages" "main" "" "axonhub gecoosac miniupnpd luci-app-timewol luci-app-upnp luci-app-wolplus luci-app-wolultra"

# ===== sing-box 过时补丁清理（2026-09-24 四机型全灭根因）=====
# VIKINGYFY/packages 的 sing-box 自带 patches/100-fix-dns-tcp-close.patch，它是针对
# 旧版 sing-box 的反向移植（引入上游从未合入的 HandleStreamDNSConnection）。当 feed 把
# sing-box 升到 1.15.0_alpha8 后，该补丁上下文已与上游源码（仍是 HandleStreamDNSRequest）
# 不匹配，OpenWrt 在 Build/Prepare 阶段应用补丁报 “Patch failed!” 并 Error 1，
# 进而令整个固件编译中断（今日 X86/H5000M/AP3000M/FM350 四个定时构建同时失败即此因）。
# 上游 immortalwrt/packages 的 sing-box 根本不携带该补丁也能正常构建，故这里在补丁确为
# 旧版（内容含 HandleStreamDNSConnection）时移除它，恢复构建。若 VIKINGYFY 后续刷新该补丁
# 为适配新源码的版本，本规则因标记不匹配而自动跳过，不会误删新版补丁。
FIX_SINGBOX_STALE_PATCH() {
	local PATCH="./packages/sing-box/patches/100-fix-dns-tcp-close.patch"
	[ -f "$PATCH" ] || { echo "sing-box: 无 100-fix-dns-tcp-close.patch，跳过"; return 0; }
	# 仅当补丁仍为旧版（引入未合入上游的 HandleStreamDNSConnection）时才移除
	if grep -q "HandleStreamDNSConnection" "$PATCH"; then
		rm -f "$PATCH"
		echo "sing-box: 移除过时补丁 100-fix-dns-tcp-close.patch（与 1.15.0_alpha8 源码不匹配）"
	else
		echo "sing-box: 100-fix-dns-tcp-close.patch 已非旧版，保留"
	fi
}
FIX_SINGBOX_STALE_PATCH

# ===== miniupnpd 过时补丁清理（2026-10-16 三机型全灭根因）=====
# immortalwrt/packages 的 miniupnpd 已升级到 2.3.11，但 feed 自带的三个补丁
# 未随源码刷新（已在本地对 miniupnpd-2.3.11 官方源码逐一实测验证）：
#   020-descr-filter-fix.patch —— 权限行解析器重写（iseol/get_sep，源自
#     yangfl 的 upstream 提交）已随 2.3.11 合入官方源码，再打即报
#     "Reversed (or previously applied) patch detected"，5/7 + 2/2 hunk 全灭；
#   030-allow-private-fix.patch —— ALLOWPRIVATEIPV4MASK 修复同样已随 2.3.11
#     合入（upnpsoap.c 已含该逻辑），补丁全部 hunks 已存在于源码；
#   040-improve-logging.patch  —— 针对 2.3.10 上下文编写，2.3.11 的
#     miniupnpd.c 已重排，4/12 hunk 无法命中，patch 直接失败。
# OpenWrt 在 Build/Prepare 阶段按序推补丁，任一失败即中断整个固件编译
# （今日 X86 / H5000M-MT / H5000M-NetMonitor 三个定时构建同时死在
# "Patch failed! Please fix 020-descr-filter-fix.patch" 即此因）。
# 保留的 010-upnp-igdv2-compat.patch 与 900-miniupnpd-format-xml-*.patch
# 对 2.3.11 可全链干净应用（已实测），不受影响。
# 移除均带内容/版本守卫：若上游后续刷新补丁或降版，规则自动跳过不误删。
FIX_MINIUPNPD_STALE_PATCHES() {
	local PATCH_DIR="../feeds/packages/net/miniupnpd"
	[ -d "$PATCH_DIR/patches" ] || { echo "miniupnpd: feed 补丁目录不存在，跳过"; return 0; }

	# 读取 feed 侧 PKG_VERSION 做版本闸门（020/030 在 < 2.3.11 的源码上仍有效）
	local VER
	VER=$(grep -m1 -oP '^PKG_VERSION:=\K.*' "$PATCH_DIR/Makefile" 2>/dev/null || true)
	case "$VER" in
		2.3.1[1-9]|2.3.[2-9][0-9]|2.[4-9].*|[3-9].*) ;;
		*) echo "miniupnpd: feed 版本 ${VER:-未知} < 2.3.11，补丁仍适配，跳过清理"; return 0 ;;
	esac

	# 020：解析器重写已入上游，补丁冗余（仅当仍是旧版重写补丁时移除）
	local P020="$PATCH_DIR/patches/020-descr-filter-fix.patch"
	if [ -f "$P020" ] && grep -q "Rewrite permission line parser" "$P020"; then
		rm -f "$P020"
		echo "miniupnpd: 移除已合入上游的补丁 020-descr-filter-fix.patch（2.3.11 已含解析器重写）"
	fi

	# 030：ALLOWPRIVATEIPV4MASK 修复已入上游，补丁冗余
	local P030="$PATCH_DIR/patches/030-allow-private-fix.patch"
	if [ -f "$P030" ] && grep -q "ALLOWPRIVATEIPV4MASK" "$P030"; then
		rm -f "$P030"
		echo "miniupnpd: 移除已合入上游的补丁 030-allow-private-fix.patch（2.3.11 已含该修复）"
	fi

	# 040：logging 补丁未入上游但上下文已过期，无法适配 2.3.11，移除以恢复构建
	local P040="$PATCH_DIR/patches/040-improve-logging.patch"
	if [ -f "$P040" ]; then
		rm -f "$P040"
		echo "miniupnpd: 移除无法适配 $VER 的补丁 040-improve-logging.patch（4/12 hunks 失配）"
	fi
}
FIX_MINIUPNPD_STALE_PATCHES

# luci-app-homeproxy（LianXia233/packages，源自 viking feed）20260914-r2 起把 LUCI_EXTRA_DEPENDS 提升为
#   sing-box (>=1.15.0)
# 但同一 feed 的 sing-box 仅有 1.15.0_alpha3；apk 版本比较中 `_alpha3` 属
# pre-release 后缀（_alpha 排在「无后缀」之前），故 1.15.0_alpha3 不满足 >=1.15.0：
#   ERROR: unable to select packages:
#     sing-box-1.15.0_alpha3-r1:
#       breaks: luci-app-homeproxy-20260914-r2[sing-box>=1.15.0]
# 构建在 world 阶段的 package/install 整体失败（2026-09-15 三机型全灭即此因）。
#
# 不能用「删掉版本约束」的写法：OpenWrt 的 apk 打包器 include/package-pack.mk
# 要求 EXTRA_DEPENDS 每一项都必须是「包名 + 空格 + 版本约束」，去掉约束会直接报
#   *** "Extra dependencies must have version constraints. sing-box seems to be unversioned."
#
# 因此这里把约束下限对齐为同一 feed 中 sing-box 的实际 PKG_VERSION（动态读取，
# 上游升版/降版均自洽）：约束合法，且一定被实际构建出的版本满足。
# 若上游要求高于 feed 实际版本，本规则以降级方式放行——以「可构建」优先，
# sing-box 实际能力由 feed 版本决定。上游发布正式版 1.15.0 后，规则自动改写为
# 相同下限，无需人工介入（此依赖也不会再阻塞构建）。
FIX_HOMEPROXY_SINGBOX() {
	local HP_MK SBOX_MK SBOX_VER CUR_VER CUR_MAIN SBOX_MAIN NEEDS_ADJUST
	HP_MK=$(find . -maxdepth 3 -type f -path "*luci-app-homeproxy/Makefile" 2>/dev/null | head -1)
	[ -n "$HP_MK" ] || { echo "homeproxy: Makefile not found, skip"; return 0; }

	if ! grep -qE '^LUCI_EXTRA_DEPENDS:=sing-box \(>=' "$HP_MK"; then
		echo "homeproxy: no '>= sing-box' EXTRA_DEPENDS constraint, no change"
		return 0
	fi

	# 约束下限取同一 feed 内 sing-box 的实际版本
	SBOX_MK=$(find . -maxdepth 3 -type f -path "*/sing-box/Makefile" 2>/dev/null | head -1)
	if [ -n "$SBOX_MK" ]; then
		# || true：sing-box Makefile 无 PKG_VERSION 行（grep 无匹配返回非零）时，
		# 在 set -e -o pipefail 下整条赋值管道会中止脚本，与下方白名单兜底相悖
		SBOX_VER=$(grep -m1 -oP '^PKG_VERSION:=\K.*' "$SBOX_MK" | tr -d '[:space:]' || true)
	fi
	# 版本串白名单：只允许数字/字母/点/下划线/连字符，避免脏数据进入 sed 表达式
	case "$SBOX_VER" in
		""|*[!0-9A-Za-z._-]*) SBOX_VER="1.15.0_alpha3" ;;
	esac

	CUR_VER=$(grep -m1 -oP '^LUCI_EXTRA_DEPENDS:=sing-box \(>=\K[^)]*' "$HP_MK")
	CUR_MAIN=${CUR_VER%%[!0-9.]*}
	SBOX_MAIN=${SBOX_VER%%[!0-9.]*}

	# 判定「约束下限在 apk 语义下高于 feed 实际版本」——只有这种情况才需要下调，
	# 其余一律不动，避免把已满足的约束收紧、或把语义写反。
	NEEDS_ADJUST=""
	if [ "$CUR_MAIN" = "$SBOX_MAIN" ]; then
		# 主版本段相同：feed 版本带 pre-release 后缀（_alpha/_beta/_rc 等）而约束
		# 要求正式版时，apk 判定为不满足（pre-release < 正式版）。
		case "$SBOX_VER" in
			*_*) case "$CUR_VER" in *_*) ;; *) NEEDS_ADJUST=1 ;; esac ;;
		esac
	elif [ "$(printf '%s\n%s\n' "$CUR_MAIN" "$SBOX_MAIN" | sort -V | tail -1)" = "$CUR_MAIN" ]; then
		NEEDS_ADJUST=1
	fi

	if [ -z "$NEEDS_ADJUST" ]; then
		echo "homeproxy: constraint (>= $CUR_VER) already satisfiable by feed sing-box $SBOX_VER, no change"
		return 0
	fi

	sed -i -E "s/^(LUCI_EXTRA_DEPENDS:=sing-box \(>=)[^)]*(\))/\1${SBOX_VER}\2/" "$HP_MK"
	echo "homeproxy: sing-box constraint (>= ${CUR_VER}) -> (>= ${SBOX_VER}) to match feed version"
}
FIX_HOMEPROXY_SINGBOX

# vnt 已移除：上游 lmq8267/luci-app-vnt 仓库与账号均已删除（clone 返回 404），
# 在 set -euo pipefail 下会导致整条构建链在导入插件步骤中止。该包未被任何
# config/*.txt 选中，删除此项不影响固件内容。如需 VNT2，请改用维护中的
# whzhni1/luci-app-vnt2（注意实际配置项名为 luci-app-vnt2）。

# H5000M 风扇插件（LianXia233 分支：3.x 原生 Rust 控制器 + 六标签 LuCI 页面，
# 由 src/Makefile 在包构建内直接调 cargo 交叉编译，见 WRT-CORE.yml 的
# Rust 交叉编译目标准备步骤）及其他专用硬件插件
UPDATE_PACKAGE "luci-app-h5000m-fancontrol" "LianXia233/luci-app-h5000m-fancontrol" "main"
UPDATE_PACKAGE "luci-app-airpi-fancontrol" "LianXia233/luci-app-airpi3000m-fancontrol" "main" "all" "luci-app-airpi-fancontrol kmod-airpi-gpio-fan"

# ===== MT5700M（方案 A）：luci-app-mt5700m monorepo 折叠 =====
# luci-app-mt5700m 是两层 monorepo：仓库根没有 Makefile，真正可编译的包是
#   luci-app-mt5700m/luci-app-mt5700m            (LuCI 壳，含 Makefile)
#   mt5700webui-openwrt-server/at-webserver/     (Rust AT 后端源码，无 OpenWrt Makefile)
# 上游发布流程（scripts/build-release.sh）会先用 cargo 交叉编译出静态二进制
# at-webserver，再把 www/5700 前端 + 二进制 + init.d 脚本“折叠”进 LuCI 壳后
# 一起编译。若只编译 LuCI 壳，固件会缺少 /usr/bin/at-webserver（以及
# /usr/sbin/mt5700m-at 软链）与 /www/5700 WebUI，管理页的 AT 终端/拨号会全部失效。
# 因此这里复刻上游折叠流程（见下方 FOLD_MT5700M）：
#   1. 把 LuCI 壳（仓库内同名子目录）提升到 package/ 一级；
#   2. 按编译目标架构用 cargo + rust-lld（自包含 musl，无需 OpenWrt 交叉工具链）
#      编译 Rust 后端：mediatek → aarch64-unknown-linux-musl，x86 → x86_64-unknown-linux-musl；
#   3. 把 www/5700、二进制、init.d 折叠进壳目录。
# 注意：不能用 UPDATE_PACKAGE 的 "all" —— 壳目录与仓库根同名，cp -rf 会复制进自身。
FOLD_MT5700M() {
	local SHELL_DIR="./luci-app-mt5700m"
	local SERVER_DIR="./luci-app-mt5700m/mt5700webui-openwrt-server/at-webserver"
	local TMP_SHELL="./luci-app-mt5700m_shell"
	local RUST_TARGET="aarch64-unknown-linux-musl"
	local BIN_PATH=""

	[ -d "$SHELL_DIR" ] || { echo "luci-app-mt5700m: clone not found, skip fold"; return 0; }
	[ -d "$SHELL_DIR/luci-app-mt5700m" ] || { echo "luci-app-mt5700m: shell dir missing in repo, skip fold"; return 0; }
	[ -d "$SERVER_DIR" ] || { echo "luci-app-mt5700m: at-webserver source missing in repo, skip fold"; return 0; }

	# 第一层：LuCI 壳（先用临时名避开与仓库根同名冲突）
	rm -rf "$TMP_SHELL"
	mv -f "$SHELL_DIR/luci-app-mt5700m" "$TMP_SHELL"

	# 目标架构 → Rust 交叉编译目标
	case "${WRT_TARGET:-${WRT_CONFIG:-}}" in
		x86) RUST_TARGET="x86_64-unknown-linux-musl" ;;
	esac

	# 折叠前端 + init.d（与后端二进制无关，先铺好目录）
	mkdir -p "$TMP_SHELL/htdocs" "$TMP_SHELL/root/usr/bin" "$TMP_SHELL/root/etc/init.d"
	cp -a "$SERVER_DIR/files/www/5700" "$TMP_SHELL/htdocs/5700"
	cp -f "$SERVER_DIR/files/etc/init.d/at-webserver" "$TMP_SHELL/root/etc/init.d/at-webserver"
	chmod 0755 "$TMP_SHELL/root/etc/init.d/at-webserver"

	# 编译 Rust 后端（std-only，零第三方依赖，rust-lld 自包含链接）
	if [ "${WRT_TEST:-false}" != "true" ]; then
		if ! command -v rustup >/dev/null 2>&1; then
			bash "$SCRIPT_DIR/install-rustup.sh"
		fi
		export PATH="$HOME/.cargo/bin:$PATH"
		rustup target add "$RUST_TARGET" >/dev/null 2>&1 || true

		BIN_PATH="$SERVER_DIR/target/$RUST_TARGET/release/at-webserver"
		if ! (cd "$SERVER_DIR" && \
			RUSTFLAGS="-C link-self-contained=yes -C linker=rust-lld" \
			cargo build --release --locked --target "$RUST_TARGET"); then
			echo "ERROR: luci-app-mt5700m: failed to build at-webserver ($RUST_TARGET)!" >&2
			echo "固件将缺少 /usr/bin/at-webserver（/usr/sbin/mt5700m-at）与 /www/5700，插件不可用。" >&2
			exit 1
		fi
		[ -f "$BIN_PATH" ] || { echo "ERROR: luci-app-mt5700m: at-webserver binary missing after build!" >&2; exit 1; }

		cp -f "$BIN_PATH" "$TMP_SHELL/root/usr/bin/at-webserver"
		chmod 0755 "$TMP_SHELL/root/usr/bin/at-webserver"
	else
		echo "luci-app-mt5700m: TEST 模式，跳过 Rust 后端编译（仅生成配置）"
	fi

	# 清理仓库根残留（含不再需要的 at-webserver 源码目录），还原正式包名
	rm -rf "$SHELL_DIR"
	mv -f "$TMP_SHELL" "$SHELL_DIR"

	if [ -f "$SHELL_DIR/root/usr/bin/at-webserver" ] && [ -f "$SHELL_DIR/htdocs/5700/index.html" ]; then
		echo "luci-app-mt5700m: folded www/5700 + at-webserver backend ($RUST_TARGET)"
	else
		echo "WARNING: luci-app-mt5700m: folded without at-webserver backend (TEST 模式)" >&2
	fi
}

# ===== MT5700（方案 B）：luci-app-mt5700 单包（Rust 后端由包内 src/Makefile 编译）=====
# 该包 Makefile 的 LUCI_DEPENDS 为空，不依赖 sms-tool_q / ubus-at-daemon。
# 包内 src/Makefile 会在 OpenWrt 包编译阶段调用宿主 cargo 交叉编译 at-webserver-rust，
# 因此这里需要预先装好 rustup + 目标 target，并把 cargo 的 PATH 追加进 GITHUB_PATH。
#
# 链接器配置只能写进 src/rust/.cargo/config.toml，不能走 RUSTFLAGS 环境变量：
# include/toplevel.mk 有
#   unexport $(foreach v,$(filter CARGO CARGO_% RUST% SCCACHE_%,$(.VARIABLES)), ...)
# 会把一切来自环境的 RUST*/CARGO_* 从包构建中摘掉，GITHUB_ENV 里的 RUSTFLAGS
# 永远到不了 cargo —— 表现为 rustc 退回宿主 cc 作链接驱动，而 cc 背后的
# /usr/bin/ld 是 x86 的 BFD，不认 aarch64 专属的 --fix-cortex-a53-843419
# （ring 的 build.rs 会为 rustls 注入该选项），最终 linking with `cc` failed。
# config.toml 由 cargo 自己读取，make 无从剥离，是唯一可靠的通道。
#
# 链接器取交叉 gcc 而非 rust-lld：rust-lld 不是编译器驱动，接不住 ring 传来的
# -Wl, 前缀参数；<arch>-openwrt-linux-musl-gcc 与固件同一份 musl，其 ld 认得
# 该 erratum 选项（build-taygedo.sh 处理 ring 用的就是它）。
SETUP_RUST_FOR_MT5700() {
	local RUST_TARGET="aarch64-unknown-linux-musl"
	case "${WRT_TARGET:-${WRT_CONFIG:-}}" in
		x86) RUST_TARGET="x86_64-unknown-linux-musl" ;;
	esac

	if [ "${WRT_TEST:-false}" = "true" ]; then
		echo "luci-app-mt5700: TEST 模式，跳过 rustup 安装（仅生成配置）"
		return 0
	fi

	if ! command -v rustup >/dev/null 2>&1; then
		bash "$SCRIPT_DIR/install-rustup.sh"
	fi
	export PATH="$HOME/.cargo/bin:$PATH"
	rustup target add "$RUST_TARGET" >/dev/null 2>&1 || true
	echo "luci-app-mt5700: rustup ready, target=$RUST_TARGET"

	# 让后续 GitHub Actions 步骤（尤其 Compile Firmware）能找到 cargo。
	# PATH 只能通过 GITHUB_PATH 追加；不要写入 GITHUB_ENV 的 PATH（会整段覆盖）。
	if [ -n "${GITHUB_PATH:-}" ]; then
		echo "$HOME/.cargo/bin" >> "$GITHUB_PATH"
	fi
	if [ -n "${GITHUB_ENV:-}" ]; then
		echo "CARGO_HOME=$HOME/.cargo" >> "$GITHUB_ENV"
		echo "RUSTUP_HOME=$HOME/.rustup" >> "$GITHUB_ENV"
	fi

	# 链接器写进 crate 目录的 .cargo/config.toml（原因见函数头注释）。
	# 写成 [target.<triple>] 段而非全局 build.rustflags：proc-macro 与 build.rs
	# 必须继续用宿主链接器，全局段会让它们一起变成交叉链接而失败。
	local CARGO_CFG_DIR="./luci-app-mt5700/src/rust/.cargo"
	if [ ! -d "./luci-app-mt5700/src/rust" ]; then
		echo "ERROR: luci-app-mt5700: 未找到 src/rust crate 目录，无法写入 cargo 配置" >&2
		return 1
	fi
	mkdir -p "$CARGO_CFG_DIR"
	local CROSS_GCC="${RUST_TARGET%%-*}-openwrt-linux-musl-gcc"
	if [ -f "$CARGO_CFG_DIR/config.toml" ]; then
		echo "luci-app-mt5700: 上游已自带 .cargo/config.toml，保留不覆盖"
	else
		cat > "$CARGO_CFG_DIR/config.toml" <<CARGOCFG
[target.$RUST_TARGET]
linker = "$CROSS_GCC"
CARGOCFG
		echo "luci-app-mt5700: 写入 .cargo/config.toml，链接器 = $CROSS_GCC"
	fi
}

case "$MT_MODE" in
	MT5700M)
		echo "MT_MODE=MT5700M：克隆并折叠 luci-app-mt5700m"
		UPDATE_PACKAGE "luci-app-mt5700m" "LianXia233/luci-app-mt5700m" "main"
		FOLD_MT5700M
		# 防污染：若 feeds/工作区意外出现 luci-app-mt5700，主动移除
		rm -rf ./luci-app-mt5700
		;;
	MT5700)
		echo "MT_MODE=MT5700：克隆 luci-app-mt5700（不安装 mt5700m / sms-tool_q / ubus-at-daemon）"
		UPDATE_PACKAGE "luci-app-mt5700" "LianXia233/luci-app-mt5700" "main"
		SETUP_RUST_FOR_MT5700
		# 防污染：若工作区意外出现 mt5700m 相关目录，主动移除
		rm -rf ./luci-app-mt5700m ./luci-app-mt5700m_shell
		;;
	*)
		echo "MT_MODE 为空：跳过所有 MT 插件克隆"
		rm -rf ./luci-app-mt5700 ./luci-app-mt5700m ./luci-app-mt5700m_shell
		;;
esac

UPDATE_PACKAGE "luci-app-h5000m-netmode" "LianXia233/luci-app-h5000m-netmode" "main"

# ===== luci-app-h5000m-netmode 的 src/ 目录清理（2026-09-29 全机型全矩阵失败根因）=====
# 该插件后端已重写为 Rust crate，仓库里保留 src/（Rust 源码），并把预编译的静态 ELF
# 直接随包发布在 root/usr/sbin 下（见插件 Makefile 顶部注释：buildroot 内没有 Rust 工具链）。
# 但 feeds/luci/luci.mk 的两个分支判断条件并不一致：
#   Build/Compile       按 $(wildcard ${CURDIR}/src/Makefile) 判断 —— 需要“有 Makefile”
#   Package/.../install 按 $(wildcard ${CURDIR}/src)         判断 —— 只要“目录存在”即可
# 于是「有 src/ 但没有 src/Makefile」这个组合会踩坑：Compile 被跳过、ipkg-install 目录
# 永远不会生成，install 阶段却仍执行 Build/Install/Default，即 make -C $(PKG_BUILD_DIR) install；
# 该目录顶层没有 Makefile，make 报 “No rule to make target 'install'” 并以 exit code 2 退出，
# 表现为 luci.mk 末尾 BuildPackage 展开的打包规则报错（luci.mk:408），进而整个 world 编译中断。
# 证据链：src/ 由插件 2026-09-28 的 c68ac211（rewrite backend as single static Rust ELF）引入，
# 本仓库 9-27 的定时构建仍全部成功，9-29 00:51 那批是首个带 src/ 的构建，
# H5000M / AP3000M / X86 / FM350 / NetWiz 五个工作流的全部 job 报错行与退出码完全一致。
# 删除 src/ 不影响产物：真正被打进包的是 root/、htdocs/、po/，二进制本来就已在仓库内预编译好。
# 本仓库不走 SETUP_RUST 路线，是因为该包根本不需要在构建机编译 Rust，直接删源最省时也最稳。
FIX_H5000M_NETMODE_SRC() {
	local SRC_DIR="./luci-app-h5000m-netmode/src"
	if [ -d "$SRC_DIR" ]; then
		rm -rf "$SRC_DIR"
		echo "h5000m-netmode: 移除无 Makefile 的 src/（否则 luci.mk install 分支会误走 Build/Install/Default）"
	else
		echo "h5000m-netmode: 无 src/ 目录，跳过"
	fi
}
FIX_H5000M_NETMODE_SRC

# Honk eBPF 透明代理：旧的首启 APK 安装方案（breeze303/openwrt-honk +
# uci-defaults 里 apk add）已于 2026-11-18 移除。原因：
#   1. 首启安装不参与构建期依赖解析，缺包只能到设备上才发现；
#   2. 上游资产是 openwrt-25.12 APK，而本仓库目标虽然已是 apk 打包，
#      但内核 BTF / kmod 依赖必须先在镜像里，离线 add 的失败面太大；
#   3. 上游 breeze303 资产停在旧版本，与 QiuSimons 正在维护的
#      luci-app-honk 已经分叉。
# 现行方案：honk 与 dae / luci-app-daeuniverse 一起由
# Scripts/fetch-packages-daeuniverse.sh 取回（2026-12 上游把独立仓库
# QiuSimons/luci-app-honk 并入 luci-app-daeuniverse，独立的 luci-app-honk
# 前端已不存在，本文件里原先的 fetch-packages-honk.sh 链路随之停用）；
# build-honk-prebuilt.sh 在 runner 侧用 rustup 官方 Rust SDK 源码交叉编译
# honk-core，产物架构跟随 target（H5000M 为 aarch64_cortex-a53），
# 由 defconfig + apk/opkg 在构建期解析全部依赖。

#更新软件包版本
UPDATE_VERSION() {
	local PKG_NAME=$1
	local PKG_MARK=${2:-false}
	local PKG_FILES=$(find ./ ../feeds/packages/ -maxdepth 3 -type f -wholename "*/$PKG_NAME/Makefile")

	if [ -z "$PKG_FILES" ]; then
		echo "$PKG_NAME not found!"
		return
	fi

	echo -e "\n$PKG_NAME version update has started!"

	for PKG_FILE in $PKG_FILES; do
		local PKG_REPO=$(grep -Po "PKG_SOURCE_URL:=https://.*github.com/\K[^/]+/[^/]+(?=.*)" $PKG_FILE)

		# GitHub API 读取：匿名仅 60 次/小时，共享 runner 出口 IP 下容易限流，
		# 表现为解析出空 tag、随后版本号比较静默跳过。带上重试并把失败显式
		# 抛出来，避免「编译全绿但版本没更新」。
		local RELEASES_JSON
		RELEASES_JSON=$(curl -fsSL --retry 3 --retry-all-errors --max-time 60 \
			"https://api.github.com/repos/$PKG_REPO/releases") || {
			echo "::error::获取 $PKG_REPO 的 releases 失败（GitHub API 限流或网络错误）" >&2
			return 1
		}
		local PKG_TAG=$(printf '%s' "$RELEASES_JSON" | jq -r "map(select(.prerelease == $PKG_MARK)) | first | .tag_name")

		local OLD_VER=$(grep -Po "PKG_VERSION:=\K.*" "$PKG_FILE")
		local OLD_URL=$(grep -Po "PKG_SOURCE_URL:=\K.*" "$PKG_FILE")
		local OLD_FILE=$(grep -Po "PKG_SOURCE:=\K.*" "$PKG_FILE")
		local OLD_HASH=$(grep -Po "PKG_HASH:=\K.*" "$PKG_FILE")

		local PKG_URL=$([[ "$OLD_URL" == *"releases"* ]] && echo "${OLD_URL%/}/$OLD_FILE" || echo "${OLD_URL%/}")

		local NEW_VER=$(echo $PKG_TAG | sed -E 's/[^0-9]+/\./g; s/^\.|\.$//g')
		local NEW_URL=$(echo $PKG_URL | sed "s/\$(PKG_VERSION)/$NEW_VER/g; s/\$(PKG_NAME)/$PKG_NAME/g")
		# 单独赋值再取第一列：local 会吞掉命令替换的退出码，配合 pipefail
		# 时必须显式判断，否则下载失败会写进一个空哈希。
		local NEW_HASH
		NEW_HASH=$(curl -fsSL --retry 3 --retry-all-errors --max-time 300 "$NEW_URL" \
			| sha256sum | cut -d ' ' -f 1) || {
			echo "::error::下载 $NEW_URL 失败，无法计算 $PKG_NAME 的 PKG_HASH" >&2
			return 1
		}

		echo "old version: $OLD_VER $OLD_HASH"
		echo "new version: $NEW_VER $NEW_HASH"

		if [[ "$NEW_VER" =~ ^[0-9].* ]] && dpkg --compare-versions "$OLD_VER" lt "$NEW_VER"; then
			sed -i "s/PKG_VERSION:=.*/PKG_VERSION:=$NEW_VER/g" "$PKG_FILE"
			sed -i "s/PKG_HASH:=.*/PKG_HASH:=$NEW_HASH/g" "$PKG_FILE"
			echo "$PKG_FILE version has been updated!"
		else
			echo "$PKG_FILE version is already the latest!"
		fi
	done
}

#UPDATE_VERSION "软件包名" "测试版，true，可选，默认为否"
#UPDATE_VERSION "sing-box"

#引入私有扩展脚本
if [ -n "${GITHUB_WORKSPACE:-}" ] && [ -f "$GITHUB_WORKSPACE/Scripts/PRIVATE.sh" ]; then
	source "$GITHUB_WORKSPACE/Scripts/PRIVATE.sh"
fi
