#!/usr/bin/env bash

set -uo pipefail

source "$HOME/Documents/Linux/Divers_Scripts/shared.sh"
source "$HOME/Documents/Linux/Divers_Scripts/pdrive_auth.sh"

msg_bold_blue "➜ MISE À JOUR PACMAN & AUR..."
    paru

if [ -n "$(flatpak list)" ]; then
    msg_bold_blue "➜ MISE À JOUR FLATPAK..."

    if [[ -n "${SSH_CONNECTION:-}" ]]; then
        # pour ne pas avoir d'erreurs d'autorisations
        flatpak update --user
        sudo flatpak update --system
    else
        flatpak update -y
    fi
fi

msg_bold_blue "➜ NETTOYAGE DES DÉPENDANCES ET DU CACHE..."
paru -c
#paru -Sc # faire -Scc pour ajouter le cache des paquets installés

msg_bold_blue "➜ NETTOYAGE DU CACHE DES ANCIENS PAQUETS..."
paccache -rk2

msg_bold_blue "➜ MISE À JOUR POWERLEVEL10K..."
git -C ${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k pull 

if check_pkg rust; then # rust et donc cargo installé
    if [[ -n $(cargo install --list) ]]; then # des binaires sont installés
        if [[ -f "$HOME"/.cargo/bin/cargo-install-update ]]; then #Cargo installé
            if [[ $(cargo install-update -al | awk '{print $4}' | grep 'yes') -gt 0 ]]; then #MaJ disponibles
                msg_bold_blue "➜ MISE À JOUR CARGO/RUST PACKAGES..."
                cargo install-update -a
            fi
        else
            msg_bold_blue "➜ INSTALLATION DE CARGO-UPDATE"
            cargo install cargo-update
        fi
    fi
fi

# >>>>>>>>>
# DOCKER
# >>>>>>>>>
if [[ $(grep -c 'ideapad 320' /sys/devices/virtual/dmi/id/product_version) -eq 1 ]]; then
    msg_bold_blue "➜ DOCKER"
    msg_bold "Sauvegarde des services Docker et qBittorrent..."

    BACKUP_DIR="$HOME/docker/backups/"

    SOURCE_DIRS=(
        "$HOME/docker/agora/data"
        "$HOME/docker/arcane"
        "$HOME/docker/baikal"
        "$HOME/docker/bentopdf"
        "$HOME/docker/convertx/data"
        "$HOME/docker/freshrss/data"
        "$HOME/docker/freshrss/extensions"
        "$HOME/docker/readeck/data/"
        "$HOME/docker/vikunja/db"
        "$HOME/docker/vikunja/files"
        "$HOME/.config/qBittorrent"
        "$HOME/.config/vpn-portforward"
        "$HOME/.config/vpn-guard"
        "$HOME/.cross-seed"
        "$HOME/.apprise"
        "$HOME/.lidarr"
        "$HOME/.local/share/qBittorrent"
        "$HOME/.ntfy"
        "$HOME/.prowlarr"
        "$HOME/.radarr"
        "$HOME/.sonarr"
        "$HOME/.scripts"
    )
    COMPOSE_FILES=(
    "$HOME/docker/arcane/docker-compose.yml"
    "$HOME/docker/agora/docker-compose.yml"
    "$HOME/docker/apprise/docker-compose.yml"
    "$HOME/docker/baikal/docker-compose.yml"
    "$HOME/docker/bentopdf/docker-compose.yml"
    "$HOME/docker/convertx/docker-compose.yml"
    "$HOME/docker/cross_seed/docker-compose.yml"
    "$HOME/docker/freshrss/docker-compose.yml"
    "$HOME/docker/lidarr/docker-compose.yml"
    "$HOME/docker/mazanoke/docker-compose.yml"
    "$HOME/docker/mobsf/docker-compose.yml"
    "$HOME/docker/ntfy/docker-compose.yml"
    "$HOME/docker/omnitools/docker-compose.yml"
    "$HOME/docker/prowlarr/docker-compose.yml"
    "$HOME/docker/radarr/docker-compose.yml"
    "$HOME/docker/readeck/docker-compose.yml"
    "$HOME/docker/sonarr/docker-compose.yml"
    "$HOME/docker/vert/docker-compose.yml"
    "$HOME/docker/vikunja/docker-compose.yml"
    )
    CONTAINERS_TO_STOP=(arcane baikal cross-seed freshrss ntfy readeck convertx lidarr vikunja radarr sonarr prowlarr agora_app)

    mkdir -p "$BACKUP_DIR"
    rm -rf "$BACKUP_DIR"/*

    # On n'arrête (et ne relance) que ce qui tourne déjà
    RUNNING=$(docker ps --format '{{.Names}}')
    TO_RESTART=()
    for c in "${CONTAINERS_TO_STOP[@]}"; do
        if grep -qx "$c" <<< "$RUNNING"; then
            TO_RESTART+=("$c")
            docker stop "$c" &> /dev/null
        fi
    done

    STAGING="$(mktemp -d)"
    mkdir -p "$STAGING/compose"
    for f in "${COMPOSE_FILES[@]}"; do
        [[ -f "$f" ]] && cp --parents "$f" "$STAGING/compose/" 2>/dev/null
    done

    rc=0
    sudo tar -czf "$BACKUP_DIR/docker-backup.tar.gz" \
    --exclude='ipc-socket' \
    -C "$STAGING" compose \
    "${SOURCE_DIRS[@]}" || rc=$?

    rm -rf "$STAGING"

    for c in "${TO_RESTART[@]}"; do
        docker start "$c" &> /dev/null
    done

    # rc=1 : fichiers modifiés pendant la lecture (qBittorrent), archive exploitable
    # rc>=2 : vrai échec -> on supprime l'archive pour que l'upload soit sauté (ABSENT)
    if (( rc >= 2 )); then
        msg_bold_red "✗ Échec de tar (code $rc), archive supprimée, l'ancienne reste dans le cloud"
        sudo rm -f "$BACKUP_DIR/docker-backup.tar.gz"
    fi

   if [[ -f "$BACKUP_DIR/docker-backup.tar.gz" ]]; then
       echo "Sauvegarde terminée, envoi vers Proton Drive..."
   fi

    PROTON_DRIVE_BIN="${PROTON_DRIVE_BIN:-proton-drive}"
    REMOTE_DIR="/my-files/Backup/docker"

    FILES=(
        "$BACKUP_DIR/docker-backup.tar.gz"
    )

    upload_overwrite() {
        local local_file="$1"
        local remote_dir="$2"
        local filename remote_path

        filename="$(basename "$local_file")"
        remote_path="${remote_dir%/}/$filename"

        "$PROTON_DRIVE_BIN" filesystem trash "$remote_path" >/dev/null 2>&1

        if "$PROTON_DRIVE_BIN" filesystem upload "$local_file" "$remote_dir" >/dev/null 2>&1; then
            echo "OK      : $filename"
        else
            msg_bold_red "ERREUR  : échec de l'upload de $filename"
        fi
    }

    proton_drive_ensure_auth || exit 1

    for f in "${FILES[@]}"; do
        if [[ -f "$f" ]]; then
            upload_overwrite "$f" "$REMOTE_DIR"
        else
            msg_bold_yellow "ABSENT  : $f"
        fi
    done

fi
# <<<<<<<<<
# DOCKER
# <<<<<<<<<
