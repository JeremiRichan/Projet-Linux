#!/bin/bash
set -e

##############################################
# VARIABLES
##############################################
DEPOT_DIR="/var/www/depot"
DEBS_DIR="$DEPOT_DIR/debs"
APACHE_CONF="/etc/apache2/sites-available/depot.conf"
SERVER_NAME="depot.local"
INDEX_FILE="$DEPOT_DIR/index2.html"
MIRROR_LIST="/etc/apt/sources.list.d/mirror.list"

##############################################
# FONCTIONS
##############################################

error() { echo "[ERREUR] $1" >&2; exit 1; }

check_sudo() {
    [ "$EUID" -eq 0 ] || error "Exécuter avec sudo"
}

install_dependencies() {
    apt update -qq || true
    apt install -y apache2 dpkg-dev >/dev/null 2>&1 || error "Impossible d'installer Apache ou dpkg-dev"
}

prepare_directories() {
    mkdir -p "$DEBS_DIR"
}

copy_debs() {
    find /var/cache/apt/archives -name "*.deb" -type f \
        -exec cp -n {} "$DEBS_DIR/" \; >/dev/null 2>&1 || true
}

generate_packages() {
    cd "$DEBS_DIR"
    dpkg-scanpackages --multiversion . /dev/null > Packages 2>/dev/null
    gzip -c Packages > Packages.gz 2>/dev/null
    cd - >/dev/null 2>&1
}

generate_index_html() {
    cat > "$INDEX_FILE" <<EOF
<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="UTF-8">
<title>Dépôt local APT</title>
<style>
body { font-family: sans-serif; padding: 20px; }
h1 { color: #2F4F4F; }
table { border-collapse: collapse; width: 100%; }
th, td { border: 1px solid #ccc; padding: 8px; text-align: left; }
tr:nth-child(even) { background-color: #f2f2f2; }
a { text-decoration: none; color: #0066cc; }
</style>
</head>
<body>
<h1>Dépôt local APT - $SERVER_NAME</h1>
<table>
<tr><th>Paquet</th><th>Lien</th></tr>
EOF

    for f in "$DEBS_DIR"/*.deb; do
        [ -f "$f" ] || continue
        base=$(basename "$f")
        echo "<tr><td>$base</td><td><a href=\"debs/$base\">Télécharger</a></td></tr>" >> "$INDEX_FILE"
    done

    echo "</table></body></html>" >> "$INDEX_FILE"
}

configure_apache() {
    if [ ! -f "$APACHE_CONF" ]; then
        cat > "$APACHE_CONF" <<EOF
<VirtualHost *:80>
  ServerName $SERVER_NAME
  DocumentRoot $DEPOT_DIR
  DirectoryIndex index2.html
  <Directory $DEPOT_DIR>
      Require all granted
  </Directory>
  Alias /debs $DEBS_DIR
  <Directory $DEBS_DIR>
      Require all granted
  </Directory>
</VirtualHost>
EOF
    fi

    a2dissite 000-default >/dev/null 2>&1 || true
    a2ensite depot.conf >/dev/null 2>&1 || error "Impossible d'activer depot.conf"
    systemctl reload apache2 >/dev/null 2>&1 || systemctl restart apache2 >/dev/null 2>&1
}

update_hosts() {
    IP=$(hostname -I | awk '{print $1}')
    grep -q "$SERVER_NAME" /etc/hosts 2>/dev/null || echo "$IP $SERVER_NAME" >> /etc/hosts
}

create_mirror_list() {
    echo "deb [trusted=yes] http://$SERVER_NAME/debs ./" > "$MIRROR_LIST"
}

main() {
    check_sudo
    install_dependencies
    prepare_directories
    copy_debs
    generate_packages
    generate_index_html
    configure_apache
    update_hosts
    create_mirror_list

    echo "cliquer ici : http://$SERVER_NAME"
}

main

