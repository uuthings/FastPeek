"""从 Stats 的传感器对照表生成 table.inc。换芯片代、Stats 出了新表时重跑一次：

    python3 Packages/FastPeekKit/Sources/Probe/table.py <Stats 源码>/Modules/Sensors/values.swift

对照表是 MIT 许可，声明见 LICENSE-Stats.txt。只要苹果芯片用得上、SMC 里有编号的条目；
英文名原样留着，中文名和用途在 Core 的 SensorNames.swift。
"""
import re
import sys
from pathlib import Path

source = Path(sys.argv[1]).read_text(encoding="utf-8")
kinds = {"temperature": "T", "voltage": "V", "current": "I", "power": "P"}
row = re.compile(r'Sensor\(key: "([^"]+)", name: "([^"]+)", group: \.\w+, type: \.(\w+), platforms: (.*?)(?:, average: true|, isComputed: true)?\)[,\n]')
foreign = re.compile(r"Intel|AMD|Northbridge|\bIA\b|System Agent|EDRAM|IMON|PCI ")


def chips(platforms: str) -> str:
    """哪几代芯片用得上：空的是都用；4b 是基础款，4p 是 Pro 和 Max"""
    if "Platform.all" in platforms or "Platform.apple" in platforms:
        return ""
    found = set(re.findall(r"\bm(\d)Gen\b", platforms))
    single = re.findall(r"\.m(\d)(Pro|Max|Ultra)?\b(?!Gen)", platforms)
    found |= {n + ("p" if size else "b") for n, size in single}
    return " ".join(sorted(found))


rows = []
for key, name, kind, platforms in row.findall(source):
    if kind not in kinds or foreign.search(name) or ".intel" in platforms:
        continue
    if "Platform" in platforms and not re.search(r"Platform\.(all|apple|m\dGen)|\.m\d", platforms):
        continue                                        # 只给 A 系列芯片的
    for i in range(10) if "%" in key else [0]:
        k = key.replace("%", str(i))
        if len(k) == 4:                                 # 长的是 HID 温度，量的不是 CPU，不用
            rows.append((k, name.replace("%", str(i)), kinds[kind], chips(platforms)))
rows = list(dict.fromkeys(rows))
head = "// 由 table.py 从 Stats 的 Modules/Sensors/values.swift 生成，别手改。MIT 许可，声明见 LICENSE-Stats.txt\n// 编号，英文名，种类，哪几代芯片（空的是都用）\n"
Path(__file__).with_name("table.inc").write_text(head + "".join('{ "%s", "%s", \'%s\', "%s" },\n' % r for r in rows), encoding="utf-8")
print(len(rows), "个候选编号")
