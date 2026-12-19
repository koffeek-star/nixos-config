# NixOS Config — `kofftokyo@nixos`

Модульная конфигурация **NixOS (`nixos-unstable`) + Flakes + Home Manager** для домашнего ПК.

## Что включено

- **Железо:** Intel Core i5-13600K (микрокод, `thermald`, ядро Linux 6.18 LTS по умолчанию) + NVIDIA RTX 4070 (открытые модули ядра `open = true`, `modesetting`, `nvidia-vaapi-driver`, `nvtop`), `zramSwap`, `fstrim`, `smartmontools`, Wi-Fi (`NetworkManager`), Bluetooth, печать Pantum (`CUPS` + `pantum-driver`), виртуализация (`libvirtd` + `virt-manager`), RGB/периферия (`openrgb`, пакет `openlinkhub`), звук через PipeWire (с правилом WirePlumber `51-bluez-no-autoswitch` против автопереключения AirPods Pro в HFP/HSP).
- **Рабочее окружение:** классический SDDM (для стабильности на NVIDIA RTX 4070) → **Hyprland** (Wayland через **UWSM**, живые симлинки `mkOutOfStoreSymlink` на Lua-конфиги из `~/nixos-config`, `hypridle` для защиты OLED-экрана, `hyprpolkitagent`) + **Serpantinum** (`github:ilyamiro/serpantinum` с файловым менеджером Ski и системным FileChooser-порталом), шрифты включая `noto-fonts-cjk-sans`.
- **Локаль и ввод:** `Asia/Yekaterinburg`, `en_US.UTF-8` (форматы `ru_RU.UTF-8`), раскладка `us,ru` с переключением по `Alt+Shift`.
- **Игры:** Steam (с Remote Play, передачей игр по локальной сети и сессией Gamescope), GameMode, MangoHud, Prism Launcher, Heroic Games Launcher.
- **Приложения и совместимость:** `programs.nix-ld`, `flatpak`, Firefox, Telegram Desktop, Discord, Thunderbird, Obsidian, LibreOffice, Gwenview, LocalSend, Google Antigravity (`antigravity-ide-fhs`, `antigravity-hub`, `antigravity-cli`), Kitty, музыкальный и медиа-стек (`mpd` + `mpd-mpris` как user-сервисы, `playerctl`, `mpc`, `rmpc`, `cava`, `easyeffects`, `pavucontrol`, `spotify`, `vlc`, `obs-studio`, `gpu-screen-recorder`, `yt-dlp`), dev/CLI (`gh`, `jq`, `fzf`, `neovim`, `nodejs`, `python3`, `# claude-code`, `btop`, `fastfetch`, `ripgrep`, `fd`, `unzip`, `p7zip`, `wl-clipboard`).
- **Прокси:** **Happ** (`github:d4hl/happ-nix/release`) с включённым TUN-демоном `happd` (в `modules/nixos/networking.nix` также оставлена закомментированная заготовка для `services.zapret`).
- **Шелл:** Zsh (автодополнение, подсказки, подсветка синтаксиса, алиасы `rebuild` и `update`).

> Конфиги `~/.config/kitty/kitty.conf`, `gtk.css` и `qt6ct.conf` намеренно **не** управляются как read-only симлинки Home Manager, чтобы автоподстройка тем **Matugen** внутри Serpantinum могла спокойно их редактировать.

## Основные горячие клавиши (Hyprland + Serpantinum)

| Клавиши | Действие |
| --- | --- |
| `Super + Enter` | Терминал (Kitty) |
| `Super + F` | Firefox |
| `Super + E` | Файловый менеджер Ski |
| `Super + D` | Лаунчер приложений |
| `Super + C` | История буфера обмена |
| `Super + Q` | Музыкальный плеер (Serpantinum) |
| `Super + M` | Музыкальный плеер (`rmpc`) |
| `Super + B` | Системная панель |
| `Super + W` | Выбор обоев |
| `Super + S` | Календарь |
| `Super + N` | Сеть / Wi-Fi |
| `Super + V` | Громкость |
| `Super + H` | Шпаргалка / настройки |
| `Super + A` | Автоскрытие панели |
| `Super + L` | Блокировка экрана |
| `Super + R` | Перезагрузка Serpantinum |
| `Alt + F4` | Закрыть окно |
| `Super + Alt + F` | Развернуть окно |
| `Super + Shift + F` | Плавающий режим |
| `Super + Стрелки` | Переключение фокуса |
| `Super + Ctrl + Стрелки` | Перемещение окна |
| `Super + Shift + Стрелки` | Изменение размера окна |
| `Super + 1..0` | Переключение воркспейса |
| `Super + Shift + 1..0` | Перенос окна на воркспейс |
| `Super + ЛКМ / ПКМ` | Перетащить / изменить размер мышью |
| `Print` / `Shift+Print` | Скриншот / с редактированием |
| `Super + Print` / `Super+Shift+Print` | Скриншот всего экрана / с редактированием |
| `Alt + Shift` | Переключение раскладки `us` ↔ `ru` |

## Первый запуск на своём ПК

1. Скопируйте или склонируйте эту папку в `~/nixos-config`.
2. Замените заглушку `hosts/nixos/hardware-configuration.nix` реальным файлом с вашего компьютера:
   ```sh
   cp /etc/nixos/hardware-configuration.nix ~/nixos-config/hosts/nixos/hardware-configuration.nix
   ```
3. Проверьте `system.stateVersion` в `hosts/nixos/default.nix` и `home.stateVersion` в `home/kofftokyo/default.nix` — оставьте версию, с которой устанавливалась ваша NixOS.
4. Добавьте изменения в индекс Git (Flakes видит только отслеживаемые файлы):
   ```sh
   cd ~/nixos-config
   git add hosts/nixos/hardware-configuration.nix
   ```
5. Соберите и примените конфигурацию:
   ```sh
   sudo nixos-rebuild switch --flake .#nixos
   ```
6. Перезагрузитесь и на экране входа SDDM выберите сессию **`Hyprland (uwsm-managed)`**.

## Повседневные команды

В Zsh уже настроены алиасы:

```sh
# Применить изменения конфига
rebuild
# или полностью:
sudo nixos-rebuild switch --flake ~/nixos-config#nixos

# Обновить все входы flake и пересобрать систему
update
# или полностью:
nix flake update --flake ~/nixos-config && sudo nixos-rebuild switch --flake ~/nixos-config#nixos
```

Обновить только конкретный модуль (например, Serpantinum или Happ):

```sh
nix flake update serpantinum --flake ~/nixos-config
nix flake update happ-nix --flake ~/nixos-config
sudo nixos-rebuild switch --flake ~/nixos-config#nixos
```

Откат после неудачного обновления:

- Быстрый: выберите предыдущую генерацию в меню загрузки `systemd-boot`.
- В репозитории: `git checkout flake.lock && sudo nixos-rebuild switch --flake .#nixos`.

## Что стоит настроить под себя

- **Мониторы:** `home/kofftokyo/hyprland/config/monitors.lua` (узнать имя выхода и доступные герцовки можно командой `hyprctl monitors`).
- **Dual-boot с Windows:** если нужен GRUB вместо `systemd-boot`, замените секцию `boot.loader` в `hosts/nixos/default.nix` (в `systemd-boot` также можно подложить EFI-загрузчик Windows).
- **Безопасность Happ (`happd`):** в `modules/nixos/networking.nix` включён `programs.happ.tunMode.enable = true;`, который запускает демон `happd` от имени `root`. Если вам нужен только SOCKS/HTTP-прокси без TUN-режима, переключите `tunMode.enable` на `false`.
- **Flake и Serpantinum:** у входа `serpantinum` в `flake.nix` намеренно **не** задан `inputs.nixpkgs.follows`, чтобы не ломать его проверенные версии `quickshell` и Rust-зависимостей.
- **Автозапуск Serpantinum:** оболочка запускается через `systemd.user.services.serpantinum` в рамках UWSM-сессии, поэтому в `home/kofftokyo/hyprland/config/autostart.lua` не нужно добавлять `serpantinumd start`.
