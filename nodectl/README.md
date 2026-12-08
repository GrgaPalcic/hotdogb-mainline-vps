# NodeCtl — OnePlus 7T 2400×1080 OLED Touch VPS Console

Native C++20 + Qt 6 QML (`eglfs_kms`) touch dashboard and integrated PTY terminal matching the **Astra 6.2** design for OnePlus 7T (`hotdogb` / `HD1901`) running Mainline Linux 7.0 + Arch Linux ARM.

## Arch Linux ARM Prerequisites

```bash
sudo pacman -S --needed base-devel cmake ninja qt6-base qt6-declarative qt6-shadertools inter-font ttf-jetbrains-mono
```

## Build & Install (on Phone)

```bash
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release && cmake --build build -j8
sudo cmake --install build --prefix /usr/local
```

## Enable OLED Touch Console Service

Install the overlay files from `../rootfs-overlay/` (`/etc/nodectl/kms.json`, `/usr/local/bin/nodectl-launch.sh`, `/etc/systemd/system/nodectl-ui.service`, and `/etc/systemd/system/hotdogb-dp-session.service.d/10-nodectl.conf`), then:

```bash
sudo chmod 755 /usr/local/bin/nodectl-launch.sh
sudo systemctl daemon-reload
sudo systemctl disable --now hotdogb-stats-screen.service
sudo systemctl enable --now nodectl-ui.service
```

When an external DisplayPort monitor is connected, `hotdogb-dp-session.service` automatically pauses `nodectl-ui.service` to hand DRM master to KDE Plasma 6 Wayland, and automatically resumes `nodectl-ui.service` upon undock.
