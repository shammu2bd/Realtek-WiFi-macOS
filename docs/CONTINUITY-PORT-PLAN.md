# RTL8821CE AirDrop and Continuity port plan

**Work branch:** `continuity/rtl8821ce-awdl-port-audit`  
**Stable baseline:** RTL88WiFi 1.0.13 on `main`  
**Status:** Source audit and read-only hardware preflight. No production radio behavior is changed in this branch yet.

## 1. What RTLAirLink actually provides

The supplied RTLAirLink source is an all-in-one macOS driver suite based on Linux `rtw89`, not a drop-in add-on for this repository's `rtw88` core. Its feature set is split across:

- `RTLAirLink.kext` and its native IO80211 front end: Wi-Fi, AWDL synchronization, peer discovery, AirDrop data transport, 802.11k/v/r and power management.
- `RTLAirBridge.kext`: separate Bluetooth HCI/RPA and `wifip2pd` service compatibility patches.
- `rtlairlink-rtgd`: an optional daemon that changes AWDL Real-Time Guided (RTG) slot duty during iPhone Mirroring.

The attached v1.1.0 README/STATUS claims live verification on **RTL8852BE + macOS Tahoe 26.7.1**, and describes RTL8852CE/RTL8852BTE as unlocked but still seeking real-hardware testers. Its supported-card table does **not** list RTL8821CE. The Wi-Fi reference uses `rtw89`; RTL88WiFi uses `rtw88`. Chip-specific CAM, RX filtering, BlockAck, TX aggregation, firmware and channel-context code cannot be copied as if the chips were interchangeable.

The RTLAirLink installer pins its native frontend/bridge to macOS kernel 25 (Tahoe 26). Its private binary patches must not be installed on this machine's Sequoia/kernel-24 system.

## 2. RTL8821CE capability boundary

Realtek describes RTL8821CE as a **1-stream 802.11ac (1x1) WLAN controller with Bluetooth 5.0 on a USB host interface** ([Realtek product specification](https://www.realtek.com/Product/Index?cate_id=194&id=587&menu_id=291)). It is not an 802.11ax/HE device. The RTL8852BE AirDrop benchmark and its HE-SU/2x2 optimizations therefore cannot be reproduced on RTL8821CE.

This does not, by itself, prove that basic AWDL is impossible. The decisive question is whether the 8821CE firmware/driver path can reliably receive and transmit AWDL traffic while either remaining on the infrastructure channel or performing bounded single-radio channel visits. RTLAirLink itself documents channel-context limitations for some other Realtek chips; the 8821CE needs its own capability and over-the-air test rather than an assumption based on stream count.

## 3. What RTL88WiFi already contains

The current RTL88WiFi source already has a substantial, experimental AWDL skeleton:

- `RTW88AWDLProtocol.hpp`: bounded AWDL action/TLV parsing, schedule and receive-aggregate helpers.
- `RTW88AWDLManager.hpp/.cpp`: AWDL peer tracking, scheduler, frame queues and timing.
- `RTL88WiFiAWDL.cpp`: IO80211 AWDL/P2P virtual-interface and BPF plumbing.
- `RTW88IEEE80211.cpp`: AWDL RX filtering, action-frame forwarding, channel switching, and direct AWDL data-frame TX/RX demultiplexing.

However, all three hardware personalities in `RTL88WiFi.kext/Contents/Info.plist` set `RTL88WiFiAWDLRadio=false`. This is deliberate. The implementation notes in `RTW88IEEE80211.hpp` say AWDL had not completed a peer exchange and that enabling it could put the radio into broad receive-filter mode, move the single PHY away from the AP channel, and stall normal `en0` traffic. The default must remain disabled until those risks are measured and fixed.

RTL88WiFi 1.0.13 also has 802.11k Neighbor Report and 802.11v BSS Transition Management paths. It does not implement operational 802.11r Fast Transition.

## 4. Feature-by-feature feasibility

| Feature | Required path | RTL8821CE status |
|---|---|---|
| AirDrop | AWDL peer synchronization/discovery, mDNS/DNS-SD and bidirectional data path | **First priority; experimental AWDL code exists, but live peer exchange is unproven** |
| Instant Hotspot | Bluetooth discovery/continuity plus Wi-Fi association and AWDL/Apple service integration | **Possible only after both BT and AWDL paths are proven** |
| Handoff / Universal Clipboard | BLE discovery/identity and AWDL/companion-link transport | **Requires Bluetooth controller identification and a separate compatible bridge** |
| Continuity Camera / Sidecar / Auto Unlock | BLE + AWDL + Apple continuity services and feature-specific negotiation | **Not a Wi-Fi-driver-only feature; each needs separate end-to-end validation** |
| iPhone Mirroring | Apple-supported Mac/iPhone eligibility, Bluetooth + Wi-Fi/AWDL, RTG scheduling/transport | **A later phase; the RTLAirLink RTG daemon is not a Sequoia drop-in** |
| 802.11r | FT-PSK/FT-SAE key hierarchy and over-the-air reassociation | **Not in RTL88WiFi 1.0.13; separate project phase** |

Apple's current [iPhone Mirroring requirements](https://support.apple.com/en-us/120421) include macOS Sequoia 15 or later and either Apple silicon or the Apple T2 Security Chip, plus iOS 18+, Bluetooth/Wi-Fi, proximity and the same Apple Account with two-factor authentication. This means the host's exact T2 status should be confirmed by the read-only preflight; the Wi-Fi driver alone cannot bypass Apple's eligibility or account requirements.

## 5. Licensing boundary

The RTLAirLink Wi-Fi driver/front-end and CLI are marked GPL-2.0-only. Its `RTLAirBridge.kext`, bridge source, RTG daemon and installer/tooling are marked AGPL-3.0-only. Do not merge AGPL-3.0 bridge code into the GPL-2.0-only RTL88WiFi driver. Any bridge port must remain a separately licensed component, with its own notices and a clean interface boundary. Preserve RTLAirLink/Owly attribution and all third-party/upstream notices for any GPL Wi-Fi adaptations.

## 6. Safe implementation sequence

### Phase 0 — read-only capability preflight

Collect exact Sequoia build/kernel, Mac model/T2 status, PCI WLAN ID, Bluetooth controller/transport/firmware, loaded kexts, `awdl0` state, AWDL manager counters, and UUIDs of the system `bluetoothd` and `wifip2pd` binaries. The audit script does not change NVRAM, kexts, Wi-Fi state, channel, pairing, or system binaries. It can optionally upload the redacted report to the user's private `RTL88WiFi-Diagnostics` repository.

### Phase 1 — make the 8821CE AWDL radio path safe

Use only a separate experimental build/boot entry. Establish action-frame TX/RX and AWDL clock/peer state first. Test same-channel operation before off-channel visits. Measure AP-channel recovery, TX queue depth, packet loss and latency. Keep a hard fail-closed gate and do not enable promiscuous RX or off-channel scheduling on the stable configuration.

### Phase 2 — AirDrop

Only after Phase 1 is stable: prove two-way peer presence, mDNS/DNS-SD visibility, data-plane delivery, large-file transfers in both directions, and routerless peer operation. Add regression tests for malformed frames, stale peers, scheduler overruns and STA queue backpressure.

### Phase 3 — Bluetooth and Continuity

Identify the actual USB Bluetooth controller and its HCI/BLE feature set. Reimplement or adapt the needed HCI/RPA behavior as a separate component. The RTLAirLink bridge uses version/UUID-specific private system-binary patching validated on Tahoe; it must be re-researched and independently validated for Sequoia before any patch can be considered. No binary patches are installed by this work branch.

### Phase 4 — iPhone Mirroring and remaining services

After AWDL and Bluetooth Continuity work: determine whether Apple's native iPhone Mirroring app already accepts this T2 Mac, then implement/test the Sequoia-compatible RTG slot-control path. Handoff, Universal Clipboard, Continuity Camera, Sidecar, Auto Unlock and Instant Hotspot each need their own pass/fail tests; an `awdl0` interface appearing is not proof that these services work.

## 7. Acceptance rule

Do not promote any experimental result into the 1.0.13 stable line until it has passed a native build on the target Mac, cold boot/load, normal Wi-Fi throughput and latency checks, sleep/wake, and real two-way device interoperability tests. A working Wi-Fi connection must never be sacrificed just to make an AWDL interface appear.
