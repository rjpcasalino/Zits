{ config, pkgs, ... }:

{
  environment.systemPackages = [ pkgs.borgbackup ];

  services.borgbackup.jobs."zits-local" = {
    paths = [
      "/home/rjpc"
      "/etc/nixos"
    ];

    exclude = [
      "**/.cache"
      "**/node_modules"
      "**/target"
      "**/__pycache__"
      "**/.direnv"
      "**/.local/share/Trash"
      "/home/rjpc/.local/share/Steam"
      "/home/rjpc/.local/share/containers"
      "**/result"
      "**/result-*"
    ];

    # /mnt/elements (WDElements4TB, ext4, 3.2 TB free) supports POSIX hard links
    # and locking required by Borg. (/mnt/mybook is exfat and cannot host Borg directly.)
    repo = "/mnt/elements/borg/zits";

    encryption.mode = "none";
    compression = "auto,zstd";
    startAt = "daily";
    persistentTimer = true;

    preHook = ''
      if ! ${pkgs.util-linux}/bin/mountpoint -q /mnt/elements; then
        echo "ERROR: /mnt/elements is not mounted; aborting borg backup." >&2
        exit 1
      fi
      mkdir -p /mnt/elements/borg
    '';

    prune.keep = {
      daily = 7;
      weekly = 4;
      monthly = 6;
    };
  };

  ## HOMELAB OFF-HOST CROSS-NODE BACKUP (bufflehead + rock + YANG -> zits:/mnt/elements/borg/homelab-offhost,
  ## plus zits critical configs/keys -> bufflehead:/mnt/mybook/backups/zits-critical)
  systemd.services.homelab-offhost-backup = {
    description = "Cross-Node Homelab Off-Host Backup (bufflehead, rock, YANG -> zits Borg + zits critical -> bufflehead)";
    after = [ "network-online.target" "mnt-elements.mount" ];
    wants = [ "network-online.target" ];
    path = with pkgs; [ bash coreutils borgbackup openssh rsync gnutar gzip util-linux ];
    serviceConfig = {
      Type = "oneshot";
      User = "rjpc";
      Group = "users";
      ExecStart = pkgs.writeShellScript "homelab-offhost-backup.sh" ''
        set -euo pipefail

        if ! mountpoint -q /mnt/elements; then
          echo "ERROR: /mnt/elements is not mounted; aborting off-host backup." >&2
          exit 1
        fi

        REPO="/mnt/elements/borg/homelab-offhost"
        STAGE="/mnt/elements/borg/staging"
        mkdir -p "$STAGE/bufflehead" "$STAGE/rock" "$STAGE/yang"

        if [ ! -f "$REPO/config" ]; then
          borg init --encryption=none "$REPO"
        fi

        SSH_OPTS="-o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new"
        FAILURES=0

        echo "=== [1/4] Syncing bufflehead (Immich DB + originals, Forgejo, Folio, Vaultwarden, Uptime Kuma) ==="
        if ssh $SSH_OPTS bufflehead 'sudo -u postgres pg_dump -Fc immich' > "$STAGE/bufflehead/immich.pgdump.tmp"; then
          mv "$STAGE/bufflehead/immich.pgdump.tmp" "$STAGE/bufflehead/immich.pgdump"
        else
          echo "WARN: bufflehead immich pg_dump failed" >&2
          rm -f "$STAGE/bufflehead/immich.pgdump.tmp"
          FAILURES=$((FAILURES + 1))
        fi

        mkdir -p "$STAGE/bufflehead/immich" "$STAGE/bufflehead/services"
        rsync -a --delete --chmod=Du+rwx,Fu+rw -e "ssh $SSH_OPTS" \
          --rsync-path="sudo rsync" \
          --exclude='thumbs/' --exclude='encoded-video/' \
          bufflehead:/mnt/wdblack/immich/ "$STAGE/bufflehead/immich/" || FAILURES=$((FAILURES + 1))

        for svc_path in /var/lib/forgejo /var/lib/immich-folio /var/backup/vaultwarden /var/lib/bitwarden_rs /var/lib/private/uptime-kuma /var/lib/homepage-dashboard/secrets.env; do
          base=$(echo "$svc_path" | sed 's#^/##; s#/#_#g')
          if ssh $SSH_OPTS bufflehead "sudo test -e '$svc_path'"; then
            if ssh $SSH_OPTS bufflehead "sudo test -d '$svc_path'"; then
              mkdir -p "$STAGE/bufflehead/services/$base"
              rsync -a --delete --chmod=Du+rwx,Fu+rw -e "ssh $SSH_OPTS" \
                --rsync-path="sudo rsync" \
                "bufflehead:$svc_path/" "$STAGE/bufflehead/services/$base/" || FAILURES=$((FAILURES + 1))
            else
              rsync -a --chmod=Fu+rw -e "ssh $SSH_OPTS" \
                --rsync-path="sudo rsync" \
                "bufflehead:$svc_path" "$STAGE/bufflehead/services/$base" || FAILURES=$((FAILURES + 1))
            fi
          fi
        done

        echo "=== [2/4] Syncing rock (/vault/rock & /vault/vaultwarden) ==="
        rm -rf "$STAGE/rock/rock" "$STAGE/rock/vaultwarden"
        if ssh $SSH_OPTS root@192.168.12.80 'tar -cf - -C /vault rock vaultwarden' | tar -xf - -C "$STAGE/rock"; then
          chmod -R u+rwX "$STAGE/rock" || true
        else
          echo "WARN: rock /vault sync failed" >&2
          FAILURES=$((FAILURES + 1))
        fi

        echo "=== [3/4] Syncing YANG (Open WebUI SQLite online backup + uploads + startup scripts) ==="
        if ssh $SSH_OPTS yang 'D:\open-webui\venv\Scripts\python.exe -c "import sqlite3, os; os.makedirs(r\"D:\open-webui\backups\", exist_ok=True); src=sqlite3.connect(r\"D:\open-webui\data\webui.db\"); dst=sqlite3.connect(r\"D:\open-webui\backups\webui-latest.db\"); src.backup(dst); dst.close(); src.close()"'; then
          scp $SSH_OPTS yang:'D:/open-webui/backups/webui-latest.db' "$STAGE/yang/webui.db" || FAILURES=$((FAILURES + 1))
          scp $SSH_OPTS yang:'D:/open-webui/start-open-webui.bat' "$STAGE/yang/start-open-webui.bat" || true
          scp $SSH_OPTS yang:'D:/open-terminal/start-open-terminal.bat' "$STAGE/yang/start-open-terminal.bat" || true
          mkdir -p "$STAGE/yang/uploads"
          scp -r $SSH_OPTS yang:'D:/open-webui/data/uploads/*' "$STAGE/yang/uploads/" 2>/dev/null || true
        else
          echo "WARN: YANG Open WebUI backup failed" >&2
          FAILURES=$((FAILURES + 1))
        fi

        echo "=== [4/4] Creating Borg archive & replicating zits critical state to bufflehead ==="
        ARCHIVE="homelab-$(date +%Y-%m-%dT%H:%M:%S)"
        borg create --stats --compression auto,zstd "$REPO::$ARCHIVE" "$STAGE"
        borg prune --list --keep-daily=7 --keep-weekly=4 --keep-monthly=6 "$REPO"
        borg compact "$REPO"

        # Reverse off-host mirror: zits critical configs, keys & docs -> bufflehead:/mnt/mybook/backups/zits-critical
        if ssh $SSH_OPTS bufflehead 'mountpoint -q /mnt/mybook && mkdir -p /mnt/mybook/backups/zits-critical'; then
          rsync -a --delete -e "ssh $SSH_OPTS" \
            --exclude='.git/objects/pack/*.tmp' --exclude='result' --exclude='result-*' \
            /etc/nixos /home/rjpc/.ssh /home/rjpc/.config/sops /home/rjpc/homelab-docs /home/rjpc/writing /home/rjpc/git/personal/pie \
            bufflehead:/mnt/mybook/backups/zits-critical/ || FAILURES=$((FAILURES + 1))
        else
          echo "WARN: bufflehead /mnt/mybook not mounted; skipped reverse mirror" >&2
          FAILURES=$((FAILURES + 1))
        fi

        echo "=== Off-host backup complete (failures=$FAILURES) ==="
        exit "$FAILURES"
      '';
    };
  };

  systemd.timers.homelab-offhost-backup = {
    description = "Daily Cross-Node Homelab Off-Host Backup Timer";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 04:30:00";
      Persistent = true;
    };
  };
}
