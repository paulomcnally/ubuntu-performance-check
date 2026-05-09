#!/bin/bash
set -euo pipefail

VERSION="1.0.0"

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

print_banner() {
  echo -e "${CYAN}"
  echo "╔═══════════════════════════════════════════════╗"
  echo "║       Ubuntu Performance Check v${VERSION}        ║"
  echo "╚═══════════════════════════════════════════════╝"
  echo -e "${NC}"
}

print_section() {
  echo ""
  echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${BLUE}  $1${NC}"
  echo -e "${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

print_ok() {
  echo -e "  ${GREEN}✓${NC} $1"
}

print_warn() {
  echo -e "  ${YELLOW}⚠${NC} $1"
}

print_error() {
  echo -e "  ${RED}✗${NC} $1"
}

check_disk() {
  print_section "DISK USAGE"

  local used avail pct
  used=$(df / --output=used --block-size=G 2>/dev/null | tail -1 | tr -d 'G ')
  avail=$(df / --output=avail --block-size=G 2>/dev/null | tail -1 | tr -d 'G ')
  pct=$(df / --output=pcent 2>/dev/null | tail -1 | tr -d ' %')

  echo "  Root partition: ${used}G used, ${avail}G available (${pct}%)"

  if [ "$pct" -lt 70 ]; then
    print_ok "Disk usage is healthy"
  elif [ "$pct" -lt 85 ]; then
    print_warn "Disk usage is elevated (${pct}%) — consider cleaning up"
  else
    print_error "Disk usage is critical (${pct}%) — free up space now"
  fi

  echo ""
  df -h / | awk 'NR==1 || NR==2'
}

check_lvm() {
  if command -v lvm &>/dev/null; then
    print_section "LVM / PARTITION LAYOUT"

    echo ""
    lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT 2>/dev/null | grep -v loop

    local total_size
    total_size=$(lsblk -b 2>/dev/null | awk '/disk/{print $4; exit}')
    if [ -n "$total_size" ]; then
      local total_gib=$(( total_size / 1073741824 ))
      echo ""
      echo "  Total disk: ${total_gib}G"
    fi
  fi
}

check_memory() {
  print_section "MEMORY"

  local total used avail swap_total swap_used
  total=$(free -h | awk '/^Mem:/{print $2}')
  used=$(free -h | awk '/^Mem:/{print $3}')
  avail=$(free -h | awk '/^Mem:/{print $7}')
  swap_total=$(free -h | awk '/^Swap:/{print $2}')
  swap_used=$(free -h | awk '/^Swap:/{print $3}')

  echo "  RAM: ${used} used / ${total} total (${avail} available)"
  echo "  Swap: ${swap_used} used / ${swap_total} total"

  local used_pct
  used_pct=$(free | awk '/^Mem:/{printf "%.0f", $3/$2 * 100}')
  if [ "$used_pct" -lt 60 ]; then
    print_ok "Memory usage is healthy (${used_pct}%)"
  elif [ "$used_pct" -lt 80 ]; then
    print_warn "Memory usage is elevated (${used_pct}%)"
  else
    print_error "Memory usage is critical (${used_pct}%) — close applications"
  fi

  if [ "$swap_used" != "0" ] || [ "$swap_used" != "0B" ]; then
    local swap_pct
    swap_pct=$(free | awk '/^Swap:/{if ($2 > 0) printf "%.0f", $3/$2 * 100; else print "0"}')
    if [ "$swap_pct" -gt 0 ] 2>/dev/null; then
      print_warn "Swap is being used (${swap_pct}%) — indicates memory pressure"
    fi
  fi
}

check_swappiness() {
  print_section "SWAPPINESS"

  local swappiness
  swappiness=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo "unknown")

  echo "  vm.swappiness = ${swappiness}"

  if [ "$swappiness" = "unknown" ]; then
    print_warn "Could not determine swappiness"
  elif [ "$swappiness" -ge 10 ] && [ "$swappiness" -le 60 ]; then
    if [ "$swappiness" -ge 60 ]; then
      print_ok "Swappiness is at a balanced level (${swappiness})"
    elif [ "$swappiness" -le 20 ]; then
      print_warn "Swappiness is very low (${swappiness}) — system may freeze when RAM runs out"
      echo "  Recommended: set vm.swappiness=60 in /etc/sysctl.conf"
    else
      print_ok "Swappiness is reasonable (${swappiness})"
    fi
  else
    print_warn "Swappiness is outside typical range (${swappiness})"
  fi
}

check_cpu_load() {
  print_section "CPU & LOAD"

  local load_1 load_5 load_15 cpus
  read -r load_1 load_5 load_15 _ < /proc/loadavg
  cpus=$(nproc)

  echo "  Load average: ${load_1}, ${load_5}, ${load_15}  (${cpus} CPUs)"
  echo "  Uptime: $(uptime -p 2>/dev/null | sed 's/up //')"

  local threshold
  threshold=$(echo "$cpus * 0.7" | bc -l 2>/dev/null | cut -d. -f1)

  if [ "$(echo "${load_1} < ${threshold}" | bc 2>/dev/null || true)" = "1" ]; then
    print_ok "CPU load is healthy"
  elif [ "$(echo "${load_1} < ${cpus}" | bc 2>/dev/null || true)" = "1" ]; then
    print_warn "CPU load is elevated (${load_1})"
  else
    print_error "CPU load is critical (${load_1}) — exceeds CPU count (${cpus})"
  fi

  echo ""
  echo "  Top CPU consumers:"
  ps aux --sort=-%cpu 2>/dev/null | head -6 | awk '{printf "  %5s  %-30s %s\n", $3"%", $11, $NF}'
}

check_top_memory() {
  print_section "TOP MEMORY CONSUMERS"

  echo ""
  printf "  %5s  %5s  %-30s  %s\n" "%CPU" "%MEM" "COMMAND" "USER"
  ps aux --sort=-%mem 2>/dev/null | head -8 | tail -7 | awk '{printf "  %5s  %5s  %-30s  %s\n", $3, $4, $11, $1}'

  echo ""
  local total_mem total_pct
  total_mem=$(free | awk '/^Mem:/{print $2}')
  total_pct=$(ps aux --sort=-%mem 2>/dev/null | awk 'NR>1{sum+=$4}END{printf "%.0f", sum}')
  echo "  Total memory represented by user processes: ${total_pct}%"
}

check_gpu() {
  print_section "GPU"

  local gpu_info
  gpu_info=$(lspci -k 2>/dev/null | grep -A 1 -iE "(vga|display|gpu)" | head -4)

  if [ -n "$gpu_info" ]; then
    echo "  $gpu_info" | while IFS= read -r line; do
      echo "  $line"
    done

    if echo "$gpu_info" | grep -qi "amd"; then
      if lsmod 2>/dev/null | grep -q amdgpu; then
        print_ok "AMD GPU driver (amdgpu) is loaded"
      fi
    elif echo "$gpu_info" | grep -qi "nvidia"; then
      if nvidia-smi &>/dev/null; then
        local gpu_temp
        gpu_temp=$(nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader 2>/dev/null | head -1)
        echo "  GPU temperature: ${gpu_temp}°C"
        print_ok "NVIDIA driver is working"
      else
        print_warn "NVIDIA GPU detected but nvidia-smi failed — driver issue?"
      fi
    fi
  else
    print_warn "Could not detect GPU"
  fi
}

check_gnome_extensions() {
  if command -v gsettings &>/dev/null && gsettings list-schemas 2>/dev/null | grep -q "org.gnome.shell"; then
    print_section "GNOME SHELL EXTENSIONS"

    local enabled disabled
    enabled=$(gsettings get org.gnome.shell enabled-extensions 2>/dev/null || echo "[]")
    disabled=$(gsettings get org.gnome.shell disabled-extensions 2>/dev/null || echo "[]")

    echo "  Extensions enabled:"
    echo "$enabled" | tr ',' '\n' | sed 's/\[//;s/\]//;s/\"//g;s/^/    - /' | sed '/^    - $/d'

    local ext_count
    ext_count=$(echo "$enabled" | tr ',' '\n' | wc -l | tr -d ' ')
    if [ "$ext_count" -le 3 ]; then
      print_ok "Extension count is low (${ext_count})"
    elif [ "$ext_count" -le 6 ]; then
      print_warn "Extension count is moderate (${ext_count}) — monitor for memory leaks"
    else
      print_error "Extension count is high (${ext_count}) — may cause GNOME Shell slowdowns"
    fi

    echo ""
    echo "  Disabled extensions:"
    echo "$disabled" | tr ',' '\n' | sed 's/\[//;s/\]//;s/\"//g;s/^/    - /' | sed '/^    - $/d'

    echo ""
    local gnome_mem
    gnome_mem=$(ps --no-headers -o rss -C gnome-shell 2>/dev/null | awk '{sum+=$1} END{printf "%.0f", sum/1024}')
    if [ -n "$gnome_mem" ]; then
      echo "  GNOME Shell memory: ${gnome_mem}MB"
      if [ "$gnome_mem" -gt 500 ]; then
        print_warn "GNOME Shell is using >500MB — consider disabling extensions"
      else
        print_ok "GNOME Shell memory is reasonable"
      fi
    fi

    local ding_mem
    ding_mem=$(ps --no-headers -o rss -C gjs 2>/dev/null | awk '{sum+=$1} END{printf "%.0f", sum/1024}')
    if [ -n "$ding_mem" ] && [ "$ding_mem" -gt 0 ]; then
      echo "  gjs (extension process) memory: ${ding_mem}MB"
    fi
  else
    print_section "GNOME SHELL"
    echo "  GNOME Shell not detected or not running"
  fi
}

check_gnome_settings() {
  if command -v gsettings &>/dev/null; then
    print_section "GNOME UI SETTINGS"

    local theme icon font dock_opacity
    theme=$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null || echo "default")
    icon=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null || echo "default")
    font=$(gsettings get org.gnome.desktop.interface font-name 2>/dev/null || echo "default")
    dock_opacity=$(gsettings get org.gnome.shell.extensions.dash-to-dock background-opacity 2>/dev/null || echo "N/A")

    echo "  GTK Theme: ${theme}"
    echo "  Icon Theme: ${icon}"
    echo "  Font: ${font}"
    echo "  Dash-to-dock opacity: ${dock_opacity}"

    if echo "$dock_opacity" | grep -q "[01]\."; then
      if [ "$(echo "$dock_opacity < 1.0" | bc 2>/dev/null)" = "1" ]; then
        print_warn "Dash-to-dock has blur/transparency (opacity: ${dock_opacity}) — heavier on GPU"
      else
        print_ok "Dash-to-dock has no transparency"
      fi
    fi
  fi
}

check_journal() {
  print_section "SYSTEMD JOURNAL"

  if command -v journalctl &>/dev/null; then
    local journal_size
    journal_size=$(journalctl --disk-usage 2>/dev/null | awk '{print $4, $5}' || echo "unknown")

    echo "  Journal size: ${journal_size}"

    if echo "$journal_size" | grep -q "G"; then
      local gb
      gb=$(echo "$journal_size" | grep -oP '[\d.]+(?=\s*G)')
      if [ "$(echo "$gb > 0.5" | bc 2>/dev/null)" = "1" ]; then
        print_error "Journal is very large (${gb}G) — run: sudo journalctl --vacuum-size=200M"
      else
        print_ok "Journal size is reasonable"
      fi
    elif echo "$journal_size" | grep -q "M"; then
      local mb
      mb=$(echo "$journal_size" | grep -oP '[\d.]+(?=\s*M)')
      if [ "$(echo "$mb > 500" | bc 2>/dev/null)" = "1" ]; then
        print_warn "Journal is large (${mb}M) — consider: sudo journalctl --vacuum-size=200M"
      else
        print_ok "Journal size is reasonable"
      fi
    fi
  fi
}

check_usb_errors() {
  print_section "USB & KERNEL ERRORS"

  local usb_errors
  usb_errors=$(dmesg 2>/dev/null | grep -iE "usb.*error|usb.*fail" | tail -5)

  if [ -n "$usb_errors" ]; then
    print_warn "USB errors detected in kernel log:"
    echo ""
    echo "$usb_errors" | while IFS= read -r line; do
      echo "    $line"
    done
  fi

  local ipheth_errors
  ipheth_errors=$(dmesg 2>/dev/null | grep -i "ipheth" | tail -3)
  if [ -n "$ipheth_errors" ]; then
    print_warn "iPhone tethering (ipheth) errors detected"
    echo "$ipheth_errors" | while IFS= read -r line; do
      echo "    $line"
    done
  fi

  if [ -z "$usb_errors" ] && [ -z "$ipheth_errors" ]; then
    print_ok "No USB or kernel errors found"
  fi
}

check_kernel_issues() {
  print_section "KERNEL ISSUES"

  local oom
  oom=$(dmesg 2>/dev/null | grep -ciE "oom|out of memory|killed process" || true)
  local hung
  hung=$(dmesg 2>/dev/null | grep -ciE "hung_task|blocked for more|softlockup|hardlockup" || true)
  local iowaittop
  iowaittop=$(ps aux --sort=-%cpu 2>/dev/null | awk '$11 ~ /kworker/ {count++} END{print count+0}')

  echo "  OOM events: ${oom}"
  echo "  Hung tasks / lockups: ${hung}"
  echo "  kworker processes: ${iowaittop}"

  if [ "$oom" -gt 0 ]; then
    print_error "Out-of-memory events occurred — system ran out of RAM"
  else
    print_ok "No out-of-memory events"
  fi

  if [ "$hung" -gt 0 ]; then
    print_error "Kernel lockups detected — system may have frozen"
  else
    print_ok "No kernel lockups"
  fi

  if [ "$iowaittop" -gt 0 ]; then
    echo ""
    echo "  Top kworkers by CPU:"
    ps aux 2>/dev/null | awk '/kworker/ {printf "  %5s  %s\n", $3, $11}' | sort -rn | head -3
  fi
}

check_services() {
  print_section "SERVICES CHECK"

  for svc in docker kubelet sshd snapd; do
    if systemctl is-active --quiet "$svc" 2>/dev/null; then
      echo "  ${svc}: $(systemctl is-active "$svc") $(systemctl is-enabled "$svc" 2>/dev/null || echo "unknown")"
    fi
  done
}

check_minikube() {
  if command -v minikube &>/dev/null; then
    print_section "MINIKUBE / K8S"

    if minikube status 2>/dev/null | grep -q "host: Running"; then
      print_warn "Minikube is running — high memory consumer"
      echo ""
      minikube status 2>/dev/null | while IFS= read -r line; do
        echo "  $line"
      done
    else
      print_ok "Minikube is not running"
    fi
  fi
}

check_docker() {
  if command -v docker &>/dev/null; then
    print_section "DOCKER"

    local containers
    containers=$(docker ps -q 2>/dev/null | wc -l)
    local images
    images=$(docker images -q 2>/dev/null | wc -l)

    echo "  Running containers: ${containers}"
    echo "  Images: ${images}"

    if [ "$containers" -gt 0 ]; then
      echo ""
      docker ps --format "  table {{.Names}}\t{{.Image}}\t{{.Status}}" 2>/dev/null
    fi
  fi
}

print_summary_verdict() {
  print_section "SUMMARY & RECOMMENDATIONS"

  local disk_pct mem_pct ext_count swappiness
  disk_pct=$(df / --output=pcent 2>/dev/null | tail -1 | tr -d ' %')
  mem_pct=$(free | awk '/^Mem:/{printf "%.0f", $3/$2 * 100}')
  ext_count=$(gsettings get org.gnome.shell enabled-extensions 2>/dev/null | tr ',' '\n' | wc -l | tr -d ' ')
  swappiness=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo "N/A")

  echo "  Disk:    ${disk_pct}% used"
  echo "  Memory:  ${mem_pct}% used"
  echo "  Extensions: ${ext_count} active"
  echo "  Swappiness: ${swappiness}"
  echo ""

  if [ "$disk_pct" -ge 85 ]; then
    echo -e "  ${RED}1. DISK SPACE is critical (${disk_pct}%)${NC}"
    echo "     Action: remove unused files, or extend partition/LVM"
  fi

  if [ "$mem_pct" -ge 80 ]; then
    echo -e "  ${RED}2. MEMORY is critically low (${mem_pct}%)${NC}"
    echo "     Action: close heavy applications, disable startup services"
  elif [ "$mem_pct" -ge 60 ]; then
    echo -e "  ${YELLOW}2. MEMORY is elevated (${mem_pct}%)${NC}"
    echo "     Action: monitor usage, consider increasing RAM or swap"
  fi

  if [ "$ext_count" -ge 7 ]; then
    echo -e "  ${YELLOW}3. Too many GNOME Shell extensions (${ext_count})${NC}"
    echo "     Action: disable unused extensions via gnome-extensions-app"
    echo "     or: gsettings set org.gnome.shell disabled-extensions \"['ext1', 'ext2']\""
  fi

  if [ "${swappiness}" != "N/A" ] && [ "${swappiness}" -le 20 ] && [ "${swappiness}" -ge 0 ]; then
    echo -e "  ${YELLOW}4. Swappiness is low (${swappiness})${NC}"
    echo "     Action: set vm.swappiness=60 in /etc/sysctl.conf"
  fi

  local journal_size_mb
  journal_size_mb=$(journalctl --disk-usage 2>/dev/null | grep -oP '[\d.]+(?=\s*M)' || echo "0")
  if [ "$(echo "$journal_size_mb > 500" | bc 2>/dev/null)" = "1" ]; then
    echo -e "  ${YELLOW}5. Systemd journal is large (${journal_size_mb}M)${NC}"
    echo "     Action: sudo journalctl --vacuum-size=200M"
  fi

  local high_mem_procs
  high_mem_procs=$(ps aux --sort=-%mem 2>/dev/null | awk 'NR>1 && $4 > 10 {count++} END{print count+0}')
  if [ "$high_mem_procs" -gt 0 ]; then
    echo -e "  ${YELLOW}6. Processes using >10% memory each${NC}"
    ps aux --sort=-%mem 2>/dev/null | awk 'NR>1 && $4 > 10 {printf "     - %s (%s%%)\n", $11, $4}'
  fi

  echo ""
  echo -e "  ${CYAN}For more: https://github.com/paulomcnally/ubuntu-performance-check${NC}"
}

main() {
  print_banner

  local timestamp
  timestamp=$(date '+%Y-%m-%d %H:%M:%S')
  echo "  Run at: ${timestamp}"
  echo "  Host:   $(hostname)"
  echo "  Kernel: $(uname -r)"

  check_disk
  check_lvm
  check_memory
  check_swappiness
  check_cpu_load
  check_top_memory
  check_gpu
  check_gnome_extensions
  check_gnome_settings
  check_journal
  check_usb_errors
  check_kernel_issues
  check_services
  check_minikube
  check_docker

  print_summary_verdict

  echo ""
  echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${GREEN}  Check complete${NC}"
  echo -e "${GREEN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

main "$@"
