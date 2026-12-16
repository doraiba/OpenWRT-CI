#
# kiri - OpenWrt package for the Kiri container engine (prebuilt full variant)
#
# 本文件不是上游 openwrt-kiri 的 kiri/Makefile，而是本仓库的「预编译」替代版：
# 由 Scripts/fetch-packages.sh 的 INSTALL_KIRI 在 make defconfig 之前覆盖到
# package/kiri/Makefile。
#
# 为什么不照上游用 rust/host 交叉编译：
#   上游 Makefile 声明 PKG_BUILD_DEPENDS:=rust/host，靠
#   `cargo build --release -p kiri -p kiri-init` 出二进制。rust/host 工具链首次
#   构建要 2~2.5 小时，之后每次也要 10~25 分钟，是纯构建期成本。
#   本包直接消费 kiri 官方 release 的完整版 deb（kiri_<ver>_arm64.deb）：
#   静态链接 musl 的 kiri/kiri-init/kiri-forge，加上上游配套的 docker CLI、
#   Compose、buildx。版本由上游以 cli_pins.rs 固定（0.3.2：Docker CLI 29.9.2、
#   Compose v5.8.0、buildx v0.38.1），与本仓库 honk / dae / taygedo / AirPi
#   的做法一致：只消费产物。
#
# 完整版而不是 kiri-lite（上游 packaging/linux/build.sh 的布局）：
#   /usr/bin/{kiri,kiri-init,kiri-forge,kfg}          引擎
#   /usr/libexec/kiri/bin/docker                      真实 docker CLI
#   /usr/libexec/kiri/docker                          wrapper（无 DOCKER_HOST/CONTEXT
#                                                     且 config 无 currentContext 时注入
#                                                     DOCKER_HOST=unix:///run/kiri/docker.sock）
#   /usr/libexec/kiri/cli-plugins/{docker-compose,docker-buildx}
#
# 我们按 OpenWrt 习惯补的链接（OpenWrt 没有 Debian update-alternatives）：
#   /usr/bin/docker                                     -> /usr/libexec/kiri/docker
#   /usr/lib/docker/cli-plugins/docker-compose          -> /usr/libexec/kiri/cli-plugins/docker-compose
#   /usr/lib/docker/cli-plugins/docker-buildx           -> /usr/libexec/kiri/cli-plugins/docker-buildx
#
# 因此**不能再选** feed 的 docker / docker-compose 包：它们会占 /usr/bin/docker
# 和 /usr/lib/docker/cli-plugins/*，和这里内置的 CLI/插件冲突。不带 dockerd、
# containerd、runc、tini（那套 daemon 与 kiri 重复且约 175MiB）。
#
# 与上游源码版的两处差异（预编译二进制不含这两个源码补丁）：
#   001-fw4-include-aware-forward-check —— 只影响 fw4 放行诊断提示的精度；
#       实际放行由 files/nftables/chain-pre/forward/10-kiri.nft 的 4 条规则完成，
#       该文件照搬，容器联网不受影响。
#   002-cgroup-controller-chain —— 只影响 cgroup 内存/PIDs 统计显示（可能为 0），
#       不影响容器运行。
#
# socket：kiri 引擎的 socket 在 /run/kiri/docker.sock。docker CLI 由上面的
# wrapper 注入 DOCKER_HOST；不经过 docker CLI、直接连默认 socket 的第三方
# 应用由 S96 kiri-docker-sock 建的 /var/run/docker.sock 软链兜住。
#
# buildx：完整版带 docker-buildx，但没有 kiri-build builder 时 buildx 会选
# kiri 不提供的 docker-driver builder，导致 docker build / compose build 失败。
# S96 会在引擎 socket 就绪后后台执行一次 `kiri build-with kiri` 建好 builder。
#
include $(TOPDIR)/rules.mk

PKG_NAME:=kiri
PKG_VERSION:=0.3.2
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=OpenWrt Kiri maintainers

include $(INCLUDE_DIR)/package.mk

define Package/kiri
  SECTION:=utils
  CATEGORY:=Utilities
  SUBMENU:=Container
  TITLE:=Kiri container engine (Docker-compatible, prebuilt)
  URL:=https://github.com/libracoder/kiri
  DEPENDS:=@(aarch64||x86_64) @!SMALL_FLASH \
	+kmod-veth +kmod-nft-core +kmod-nft-nat +kmod-nft-fib \
	+kmod-nf-conntrack +kmod-nf-nat +firewall4 +ca-bundle \
	+ucode +ucode-mod-uci +ucode-mod-fs
endef

define Package/kiri/config
	source "$(SOURCE)/Config.in"
endef

define Package/kiri/description
 Kiri is a small Docker Engine API compatible container runtime. On Linux it
 runs containers directly on the host kernel with namespaces, cgroup v2 and
 overlayfs; there is no VM, dockerd, containerd or runc.

 This is the prebuilt (statically linked aarch64 musl) variant: the engine
 binaries are downloaded from Kiri's official release instead of being
 cross-compiled with rust/host. No rust toolchain is pulled into the build.
endef

define Package/kiri/conffiles
/etc/config/kiri
endef

# 预编译产物由 INSTALL_KIRI 放到 ./local/，这里只做存在性守卫，
# 避免 fetch 步骤静默失败时打出一个缺件（无引擎或没有内置 docker CLI）的包。
define Build/Prepare
	@for b in kiri kiri-init kiri-forge; do \
		test -x ./local/usr/bin/$$$$b || { \
			echo "ERROR: local/usr/bin/$$$$b missing — Scripts/fetch-packages.sh 的 INSTALL_KIRI 未执行或解包失败"; \
			exit 1; \
		}; \
	done; \
	for f in usr/libexec/kiri/bin/docker usr/libexec/kiri/docker \
		usr/libexec/kiri/cli-plugins/docker-compose \
		usr/libexec/kiri/cli-plugins/docker-buildx; do \
		test -f ./local/$$$$f || { \
			echo "ERROR: local/$$$$f missing — 完整版 kiri deb 解包失败或上游包结构已变"; \
			exit 1; \
		}; \
	done
endef

define Build/Compile
endef

define Package/kiri/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./local/usr/bin/kiri $(1)/usr/bin/kiri
	$(INSTALL_BIN) ./local/usr/bin/kiri-init $(1)/usr/bin/kiri-init
	$(INSTALL_BIN) ./local/usr/bin/kiri-forge $(1)/usr/bin/kiri-forge
	$(LN) kiri-forge $(1)/usr/bin/kfg

	# 完整版内置的 docker CLI / Compose / buildx（上游布局保留在
	# /usr/libexec/kiri/ 下），并按 OpenWrt 习惯补 /usr/bin/docker wrapper
	# 和标准插件目录的软链。
	$(INSTALL_DIR) $(1)/usr/libexec/kiri/bin $(1)/usr/libexec/kiri/cli-plugins
	$(INSTALL_BIN) ./local/usr/libexec/kiri/bin/docker $(1)/usr/libexec/kiri/bin/docker
	$(INSTALL_BIN) ./local/usr/libexec/kiri/docker $(1)/usr/libexec/kiri/docker
	$(INSTALL_BIN) ./local/usr/libexec/kiri/cli-plugins/docker-compose \
		$(1)/usr/libexec/kiri/cli-plugins/docker-compose
	$(INSTALL_BIN) ./local/usr/libexec/kiri/cli-plugins/docker-buildx \
		$(1)/usr/libexec/kiri/cli-plugins/docker-buildx
	$(LN) /usr/libexec/kiri/docker $(1)/usr/bin/docker
	$(INSTALL_DIR) $(1)/usr/lib/docker/cli-plugins
	$(LN) /usr/libexec/kiri/cli-plugins/docker-compose \
		$(1)/usr/lib/docker/cli-plugins/docker-compose
	$(LN) /usr/libexec/kiri/cli-plugins/docker-buildx \
		$(1)/usr/lib/docker/cli-plugins/docker-buildx

	$(INSTALL_DIR) $(1)/etc/config $(1)/etc/init.d $(1)/etc/uci-defaults
	$(INSTALL_CONF) ./files/kiri.config $(1)/etc/config/kiri
	$(INSTALL_BIN) ./files/kiri.init $(1)/etc/init.d/kiri
	$(INSTALL_BIN) ./files/kiri.uci-defaults $(1)/etc/uci-defaults/90-kiri

	# 自用定制：H5000M 没有独立数据盘，kiri 的 data_root 校验又拒绝 overlay，
	# 因此用 S19 的 bind 挂载把 /overlay/kiri-data 变成 /opt/kiri 的真实 f2fs
	# 挂载点；99-kiri-datadir 在首启时 enable 该服务。详见 Scripts/kiri/ 两个文件。
	$(INSTALL_BIN) ./local/etc/init.d/kiri-datadir $(1)/etc/init.d/kiri-datadir
	$(INSTALL_BIN) ./local/etc/uci-defaults/99-kiri-datadir $(1)/etc/uci-defaults/99-kiri-datadir

	# 自用定制：裸 `docker ps` 与直接连 socket 的第三方应用可用；同时在后台
	# 建好 buildx 的 kiri-build builder。/var 是 tmpfs，所以是 S96 开机服务
	# （kiri 是 S95），不能放 uci-defaults。
	$(INSTALL_BIN) ./local/etc/init.d/kiri-docker-sock $(1)/etc/init.d/kiri-docker-sock

	$(INSTALL_DIR) $(1)/usr/share/kiri
	$(INSTALL_DATA) ./files/usr/share/kiri/regen_daemon_json.uc \
		$(1)/usr/share/kiri/regen_daemon_json.uc

	$(INSTALL_DIR) $(1)/usr/share/nftables.d/chain-pre/forward
	$(INSTALL_DATA) ./files/nftables/chain-pre/forward/10-kiri.nft \
		$(1)/usr/share/nftables.d/chain-pre/forward/10-kiri.nft
	$(INSTALL_DIR) $(1)/usr/share/nftables.d/chain-pre/input
	$(INSTALL_DATA) ./files/nftables/chain-pre/input/10-kiri-dns.nft \
		$(1)/usr/share/nftables.d/chain-pre/input/10-kiri-dns.nft

	$(INSTALL_DIR) $(1)/usr/share/licenses/kiri
	if [ -f ./local/usr/share/doc/kiri/LICENSE ]; then \
		$(INSTALL_DATA) ./local/usr/share/doc/kiri/LICENSE \
			$(1)/usr/share/licenses/kiri/LICENSE; \
	fi
	if [ -f ./local/usr/share/doc/kiri/NOTICE ]; then \
		$(INSTALL_DATA) ./local/usr/share/doc/kiri/NOTICE \
			$(1)/usr/share/licenses/kiri/NOTICE; \
	fi
endef

# 把 socket 兼容软链服务登记进 rc.d。rc.common 认 IPKG_INSTROOT，构建期跑也能
# 正确写进固件的 /etc/rc.d，所以不需要额外判断。
define Package/kiri/postinst
#!/bin/sh
/etc/init.d/kiri-docker-sock enable
exit 0
endef

$(eval $(call BuildPackage,kiri))

