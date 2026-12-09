# 🍰 CAKE for UniFi Dream Machine Pro

**Keep UniFi Smart Queues in charge of WAN setup. Let CAKE do the shaping.**

**First published:** December 9, 2026.

![Platform: UDM Pro](https://img.shields.io/badge/platform-UDM%20Pro-0559C9?logo=ubiquiti&logoColor=white)
![Queue: CAKE](https://img.shields.io/badge/queue-CAKE-DB2777)
![Installer: POSIX shell](https://img.shields.io/badge/installer-POSIX%20shell-374151)

[Features](#-features) · [Requirements](#-requirements) · [Install](#-installation) · [Link framing](#link-framing) · [Verify](#-verification) · [Firmware upgrades](#-firmware-upgrades) · [Roll back](#-rollback)

## ⭐ Features

- Replaces the stock HTB and fq_codel trees with CAKE in both directions on each selected WAN.
- Uses Diffserv4 and NAT-aware per-device fairness. Download CAKE classifies packets before clearing their DSCP marks. Upload CAKE filters redundant TCP ACKs.
- Keeps UniFi’s ingress redirect and reads the rates from the Smart Queues it provisions.
- Reapplies CAKE after reboot or WAN reprovisioning through a systemd timer. The timer checks every 30 seconds.

## 🛠 Requirements

- **Verified baseline:** UDM Pro running **UniFi OS 6.0.19** and **UniFi Network 11.1.61**, with kernel **4.19.152-ui-alpine** and **iproute2 5.9.0**.
- **Minimum versions:** The earliest independently confirmed CAKE support in the UDM Pro kernel and `tc` is **UniFi OS 6.0.7**. That is a lower compatibility reference for CAKE itself. This project has been tested end to end on the verified baseline above. The minimum UniFi Network version is unknown. Compatibility depends on the stock HTB Smart Queues and IFB redirect described below. [Independent UDM Pro CAKE compatibility notes](https://github.com/fbernier/udm-cake#will-it-work-on-my-model)
- Root SSH access to the gateway and Smart Queues enabled for every selected WAN.
- The defaults target `eth8` and UniFi’s matching `ifbeth8` download device on a DOCSIS connection. Check the WAN and download device names before installing.

## 💾 Installation

**1. Confirm UniFi’s queue layout.** SSH to the gateway and run these commands. Substitute the actual WAN interface if needed.

```sh
tc qdisc show dev eth8
tc qdisc show dev ifbeth8
tc filter show dev eth8 parent ffff:
```

On a stock setup, look for an HTB root on both devices and a redirect from the WAN to the download device.

**2. Install from your computer.** Replace the example address with your gateway’s address. SSH will prompt for credentials if a key is unavailable.

```sh
git clone https://github.com/sapireli/unifi-udm-pro-cake.git
cd unifi-udm-pro-cake
./install.sh root@192.0.2.1
```

The installer copies the script to `/data/unifi-cake`, enables the systemd timer, and prints the active CAKE queues. Use the same command after pulling updates. If CAKE is already attached when you change a queue option, reapply the WAN Smart Queues settings in UniFi to rebuild the queues. The timer will convert them using the updated options.

## ⚙ Tuning

**Set rates in UniFi.** Start around 90% of the download and upload speeds your connection can consistently sustain, then adjust in small steps while measuring throughput and latency under load. A wired client gives the clearest result. The number printed by CAKE is the shaper rate with framing accounted for.

### Link framing

Choose a preset per WAN. Each uses `noatm` in both directions. The minimum packet unit (MPU) is the smallest size CAKE counts against the shaper.

| Preset | Overhead | MPU | Use for |
| --- | ---: | ---: | --- |
| `cable` (default) | 22 B | 64 B | DOCSIS below 760 Mbps, with allowance for a VLAN tag |
| `cable-fast` | 42 B | 84 B | DOCSIS at 760 Mbps or faster, with conservative Ethernet framing |
| `fiber` | 44 B | 84 B | FTTH or metro Ethernet when the provider’s exact encapsulation is unknown |
| `cellular` | 38 B | 84 B | Ethernet handoff from an LTE or 5G modem or router |

The cellular preset accounts for the Ethernet handoff. Cellular radio overhead and capacity vary, so start with rates that hold up during busy periods and verify latency under load. The preset uses fixed rates from Smart Queues. For links with known framing that differs from the presets, adjust the relevant values in `apply-cake.sh`. [CAKE manual](https://man7.org/linux/man-pages/man8/tc-cake.8.html) · [OpenWrt SQM tuning](https://openwrt.org/docs/guide-user/network/traffic-shaping/sqm-details)

Choose one example for `/data/unifi-cake/settings.env` and substitute your WAN interface name.

```sh
CAKE_WANS="eth8:::cable"      # DOCSIS below 760 Mbps
CAKE_WANS="eth8:::cable-fast" # DOCSIS at 760 Mbps or faster
CAKE_WANS="eth8:::fiber"      # FTTH or metro Ethernet
CAKE_WANS="eth8:::cellular"   # Ethernet-connected LTE or 5G modem
```

For a live WAN, reapply its Smart Queues settings in UniFi after changing the preset. Check the `overhead` and `mpu` values in `tc qdisc show` once the timer has run.

### Multiple WANs

The default is `eth8`. To select more WANs, set `CAKE_WANS` in
`/data/unifi-cake/settings.env` on the gateway. The installer preserves this
file. Separate profiles with spaces. Each profile is
`WAN[:DOWNLOAD_DEVICE[:UPLOAD_RATE[:FRAMING]]]`. Leave a field empty to
use its default. The download device defaults to `ifb` plus the WAN
name, upload follows the UniFi rate, and framing defaults to `cable`.

```sh
# On the gateway
install -d -m 755 /data/unifi-cake
cat > /data/unifi-cake/settings.env <<'SETTINGS'
CAKE_WANS="eth8:::fiber eth7:::cellular"
SETTINGS
systemctl start unifi-cake.service
```

For a first installation, create the settings file and run the installer
instead of starting the service manually.

For a DOCSIS WAN with an explicit download device and upload cap, use
`eth8:ifbeth8:21Mbit:cable`. After editing the framing on an already
shaped WAN, reapply its Smart Queues settings in UniFi so the timer can
rebuild CAKE with the new preset.
Each WAN uses its own UniFi Smart Queues and ingress redirect. An interface
that UniFi has yet to provision is skipped independently. If you remove a
WAN from the list, reapply that WAN's Smart Queues settings to restore HTB.

## 🔍 Verification

On the gateway, check the timer and the queues. Replace the device names if you configured another WAN.

```sh
systemctl is-active unifi-cake.timer
tc -s qdisc show dev eth8
tc -s qdisc show dev ifbeth8
journalctl -u unifi-cake.service -b --no-pager
```

Both roots should show `cake` with `diffserv4`. Watch the `pkts` row while traffic flows. The Bulk, Video, and Voice counters reflect the DSCP markings that reach CAKE, so ordinary unmarked traffic goes into Best Effort. Optional throughput smoke test from a client with Python 3 and curl:

```sh
python3 benchmark-download.py
```

If the timer is active but the queues stay on HTB, check the interface names, the ingress redirect, and the service journal.

To test the installed script with all framing presets and WAN selection, run the smoke test from your checkout. It uses a separate network namespace on the gateway and leaves the live queues alone.

```sh
ssh root@192.0.2.1 'sh -s' < tests/router-smoke.sh
```

## 🔄 Firmware upgrades

UniFi OS upgrades can reset custom units under `/etc/systemd/system` even when they keep the files and settings under `/data`. After upgrading, check the timer and WAN queues. If the CAKE units are missing, restore them from the gateway's existing copy. This needs no download or package installation. [UDM Pro upgrade testing through UniFi OS 6.0.19](https://github.com/scttfrdmn/udm-pro-timemachine#what-firmware-updates-actually-reset-v5x-and-v6x)

```sh
ssh root@192.0.2.1 /data/unifi-cake/restore.sh
```

If `/data/unifi-cake` is missing, rerun `./install.sh` from the checkout. If the new firmware changes the Smart Queues layout, check the interface names and redirect before reapplying.

Gateways with an existing [udm-boot runner](https://github.com/unifi-utilities/unifi-common) can optionally invoke the restore script at boot:

```sh
# On the gateway, with udm-boot already installed and enabled
ln -s /data/unifi-cake/restore.sh /data/on_boot.d/90-unifi-cake.sh
```

Automatic recovery depends on the runner surviving the upgrade. If the upgrade clears the runner's unit too, use the SSH restore command. The restore path was tested by removing and recreating the CAKE units on UniFi OS 6.0.19.

## ↩ Rollback

Run this on the gateway to stop automatic conversion:

```sh
systemctl disable --now unifi-cake.timer
```

If you enabled the optional boot hook, remove `/data/on_boot.d/90-unifi-cake.sh` before rebooting.

Reapply the WAN Smart Queues settings in UniFi or reboot the gateway. Verify that both root queues show HTB again.

## 🙌 Acknowledgements

The queue replacement approach follows [Keljian’s UniFi CAKE project](https://github.com/Keljian/unifi-cake-sqm). The use of CAKE for both rate shaping and priority tiers follows the same model as [OpenWrt’s layer_cake.qos](https://github.com/tohojo/sqm-scripts/blob/main/src/layer_cake.qos). This is a community project for UniFi gateways.
