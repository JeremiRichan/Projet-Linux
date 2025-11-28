#!/bin/bash

MOUNT_POINT="/media/jeremi/ca38e3b7-62be-476e-aa8b-4938768b5980"
UUID="ca38e3b7-62be-476e-aa8b-4938768b5980"
CONFIG_FILE="/etc/quota/test_users.conf"
EMAIL="jeremirichantossy@gmail.com"
SCRIPT_PATH="$(realpath "$0")"
LOG_DIR="/var/log/quota"

if [ "$(id -u)" != "0" ]; then
  echo "ERREUR: executer en tant que root" >&2
  exit 1
fi

# Installer dependances
installer_dependances() {
  apt-get update -y >/dev/null 2>&1
  apt-get install -y quota mailutils >/dev/null 2>&1
}

# Recharger systemd
recharger_systemd() {
  systemctl daemon-reload >/dev/null 2>&1
}

# Configurer fstab pour usrquota
configurer_fstab() {
  if ! grep -q "UUID=$UUID.*usrquota" /etc/fstab; then
    sed -i "s|UUID=$UUID[[:space:]]\+$MOUNT_POINT[[:space:]]\+ext4[[:space:]]\+[^[:space:]]\+|UUID=$UUID $MOUNT_POINT ext4 defaults,usrquota|" /etc/fstab >/dev/null 2>&1
  fi
}

# Demontrer si besoin
demonter_partition() {
  if mountpoint -q "$MOUNT_POINT"; then
    umount "$MOUNT_POINT" >/dev/null 2>&1
  fi
}

# Monter avec usrquota
monter_avec_quotas() {
  mount "$MOUNT_POINT" >/dev/null 2>&1
  if ! mount | grep " $MOUNT_POINT " | grep -q usrquota; then
    echo "ERREUR: usrquota non actif" >&2
    exit 1
  fi
}

# Initialiser fichiers de quota
initialiser_quota() {
  rm -f "$MOUNT_POINT"/quota.{user,group} "$MOUNT_POINT"/aquota.{user,group} >/dev/null 2>&1
  quotacheck -cugm "$MOUNT_POINT" >/dev/null 2>&1
  quotaon "$MOUNT_POINT" >/dev/null 2>&1
}

# Definir quotas utilisateurs
definir_10go() {
  mkdir -p /etc/quota >/dev/null 2>&1
  cat > "$CONFIG_FILE" <<FIN
bob:10240:12288
jean:10240:12288
FIN
}

# Appliquer quotas
appliquer_quotas() {
  while IFS=: read -r user soft_mo hard_mo; do
    [ -z "$user" ] && continue
    if id "$user" >/dev/null 2>&1; then
      setquota -u "$user" $((soft_mo * 1024)) $((hard_mo * 1024)) 0 0 "$MOUNT_POINT" >/dev/null 2>&1
    fi
  done < "$CONFIG_FILE"
}

# Generer rapport
generer_rapport() {
  mkdir -p "$LOG_DIR" >/dev/null 2>&1
  local RAPPORT_FILE="$LOG_DIR/quota_rapport_$(date +%Y-%m-%d).txt"
  repquota -us "$MOUNT_POINT" > "$RAPPORT_FILE" 2>/dev/null || echo "Aucun quota" > "$RAPPORT_FILE"
  echo "$RAPPORT_FILE"
}

# Envoyer email via mail
envoyer_email() {
  local RAPPORT_FILE="$1"
  local SUJET="Quotas — $(hostname) — $(date +%Y-%m-%d)"
  
  if command -v mail >/dev/null 2>&1; then
    mail -s "$SUJET" "$EMAIL" < "$RAPPORT_FILE" >/dev/null 2>&1
    if [ $? -eq 0 ]; then
      echo "OK: email envoye a $EMAIL via mail"
    else
      echo "ERREUR: email echoue — verifier postfix/mailutils" >&2
    fi
  else
    echo "ERREUR: mail non installe" >&2
  fi
}

# Ajout du script au crontab (lundi 07:00) une seule fois
configurer_crontab() {
  CRON_JOB="0 7 * * 1 $SCRIPT_PATH >/dev/null 2>&1"
  crontab -l 2>/dev/null | grep -F "$SCRIPT_PATH" >/dev/null
  if [ $? -ne 0 ]; then
    (crontab -l 2>/dev/null; echo "$CRON_JOB") | crontab -
    echo "OK: cron ajoute pour execution tous les lundis a 07:00"
  else
    echo "INFO: cron deja configure"
  fi
}

# Orchestrateur
main() {
  echo "=== Script quota==="
  installer_dependances
  recharger_systemd
  configurer_fstab
  demonter_partition
  monter_avec_quotas
  initialiser_quota
  definir_10go
  appliquer_quotas
  local RAPPORT=$(generer_rapport)
  envoyer_email "$RAPPORT"
  configurer_crontab
  echo "=== Termine ==="
}

main

