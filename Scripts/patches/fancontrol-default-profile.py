#!/usr/bin/env python3
"""把出厂「均衡」曲线整条换成自定义梯度：

    20:0,35:0,40:35,55:52,60:65,75:90,85:100

背景（2026-11-13 起只改 40℃ 一档；2026-12-23 按需求改为整条曲线）：
  包自带的 root/etc/config/h5000m_fancontrol 模板里，默认档案是
      option curve 'balanced'
      option curve_balanced '20:0,35:0,40:50,55:60,70:75,85:90,95:100'
  40℃ 给 50%（pwm 128），而 H5000M 日常待机就在 40~43℃，等于开机就半速吹。
  kernel DT 的 cooling-levels 第一档是 90（约 35%），再低的请求会被硬件抬到
  90 —— 所以 40℃ 给 35% 正好落在硬件下限上，是「能听到的最低档」；55℃ 以后
  用 52/65/90/100 逐档拉高，让升温段更线性，85℃ 直接满速。

只改 `curve_balanced` 这一条：
  - 模式（`curve`）保持 `balanced`，不改默认行为；
  - 静音档案（`curve_silent`）与自定义档案（`curve_custom`）保持包出厂值。

注意 sysupgrade 保留配置时 /etc/config 里的旧值优先，本补丁不会覆盖用户已
调好的机器 —— 这正是期望行为。

用法：
  fancontrol-default-profile.py <包目录>

幂等：已是目标串则直接跳过；找不到 curve_balanced、解析失败、分段不再包含
40℃ 或曲线不合法（温度非严格递增/占空比下降/越界）则非零退出，让构建在
导入插件阶段显式失败，而不是静默发一条旧曲线。
"""

import os
import re
import sys

REL = "root/etc/config/h5000m_fancontrol"

# 目标：均衡曲线整条替换为自定义梯度
KEY = "curve_balanced"
TARGET = "20:0,35:0,40:35,55:52,60:65,75:90,85:100"
REQUIRED_TEMP = 40


def die(msg):
    sys.stderr.write("fancontrol-default-profile: %s\n" % msg)
    raise SystemExit(1)


def resolve(path):
    if os.path.isfile(path):
        if not path.endswith("h5000m_fancontrol"):
            die("传入的是文件但不是配置模板: %s" % path)
        return path
    target = os.path.join(path, REL)
    if os.path.isfile(target):
        return target
    die("找不到 %s（包目录=%s）。若上游调整了 root/etc/config 布局，请同步更新本脚本的 REL。" % (REL, path))


def parse_spec(spec):
    """解析 '20:0,35:0,...'；格式错误返回 None。"""
    points = []
    for pair in spec.split(","):
        pair = pair.strip()
        if not pair:
            continue
        try:
            t_str, p_str = pair.split(":", 1)
            t, p = int(t_str), int(p_str)
        except ValueError:
            return None
        points.append((t, p))
    return points


def validate(points):
    """返回错误说明；合法返回 None。温度严格递增，占空比不下降（允许平台段），均在 0~100。"""
    if not points:
        return "曲线为空"
    last_t = None
    last_p = None
    for t, p in points:
        if not 0 <= t <= 150:
            return "温度越界: %d" % t
        if not 0 <= p <= 100:
            return "占空比越界: %d" % p
        if last_t is not None and t <= last_t:
            return "温度未严格递增: %d -> %d" % (last_t, t)
        if last_p is not None and p < last_p:
            return "占空比下降: %d%% -> %d%%" % (last_p, p)
        last_t, last_p = t, p
    return None


def main():
    if len(sys.argv) != 2:
        die("用法: %s <包目录 | h5000m_fancontrol 路径>" % sys.argv[0])

    target_points = parse_spec(TARGET)
    err = validate(target_points)
    if err:
        die("脚本内置 TARGET 不合法: %s (%s)" % (TARGET, err))

    path = resolve(sys.argv[1])
    with open(path, encoding="utf-8") as fh:
        src = fh.read()

    pat = re.compile(r"^(\s*option\s+%s\s+)'([^']*)'" % re.escape(KEY), re.M)
    found = pat.findall(src)
    if len(found) != 1:
        die(
            "锚点 %r 匹配 %d 次（应为 1）。上游可能改了配置模板，请核对后再更新本脚本。"
            % ("option " + KEY, len(found))
        )

    old_spec = found[0][1]
    if old_spec == TARGET:
        print("fancontrol-default-profile: %s 已是目标曲线，跳过 %s" % (KEY, path))
        return 0

    old_points = parse_spec(old_spec)
    if old_points is None:
        die("%s 的现有值无法解析: %r" % (KEY, old_spec))
    err = validate(old_points)
    if err:
        die("%s 的现有值不合法（%s）: %r" % (KEY, err, old_spec))
    if not any(t == REQUIRED_TEMP for t, _ in old_points):
        die(
            "%s 里没有 %d℃ 这个点：%s。上游可能调整了曲线分段，请核对后再更新本脚本。"
            % (KEY, REQUIRED_TEMP, old_spec)
        )

    src = pat.sub(lambda m: "%s'%s'" % (m.group(1), TARGET), src, count=1)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(src)

    print("fancontrol-default-profile: %s %s -> %s" % (KEY, old_spec, TARGET))
    return 0


if __name__ == "__main__":
    sys.exit(main())
