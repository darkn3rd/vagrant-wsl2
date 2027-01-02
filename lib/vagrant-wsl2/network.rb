# frozen_string_literal: true

require "ipaddr"

module VagrantPlugins
  module Wsl2
    # Shell scripts that give a distro a network of its own.
    #
    # WSL runs all distros in one Linux network namespace, where only one of
    # them can listen on port 80. /sbin/init is replaced with a script that
    # creates another namespace and starts systemd in it, so every service of
    # the distro is in there from the start. Commands from wsl.exe begin in the
    # shared one and have to enter it.
    module Network
      INIT  = "/usr/local/sbin/vagrant-wsl2-init"
      DIR   = "/run/vagrant-wsl2"
      LOG   = "/var/log/vagrant-wsl2-init.log"
      UNIT  = "vagrant-wsl2-forward-"
      # Exit status of PRIVATE when the distro can't have its own network.
      UNSUPPORTED = 3

      # The guest gets an unused address of the WSL subnet, and the shared
      # namespace answers ARP requests for it. That needs nothing but `ip`:
      # many images have neither nft nor iptables for NAT. The address is random
      # because Windows remembers the MAC address of one it has seen, and that
      # changes when the WSL VM restarts.
      # Whatever goes wrong, systemd still starts.
      #
      # An address of a private_network is added here rather than by `vagrant
      # up`, so that a service can already listen on it when it starts.
      INIT_SCRIPT = <<~'SH'.gsub("@DIR@", DIR).gsub("@LOG@", LOG).freeze
        #!/bin/sh
        # Installed by vagrant-wsl2. Starts systemd in a network namespace of
        # its own, so that this distro can use the same ports as others.
        export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
        dir=@DIR@
        private="@PRIVATE@"

        if [ "$1" = --set-up-network ]; then
          set -ex
          touch $dir/host $dir/guest
          mount --bind /proc/self/ns/net $dir/host
          unshare --net=$dir/guest true

          set -- $(ip -4 -o addr show dev eth0)
          cidr=$4
          mtu=$(cat /sys/class/net/eth0/mtu)
          IFS=./ read -r a b c d bits <<EOF
        $cidr
        EOF
          size=$((1 << (32 - bits)))
          own=$(( (a << 24) + (b << 16) + (c << 8) + d ))
          gateway=$(ip route show default dev eth0 | sed -n 's/.*via \([0-9.]*\).*/\1/p')

          # Without MAC addresses set here, udev of every other distro that
          # starts gives the link another one, and this guest is then cut off
          # until it notices.
          n=1
          until ip link add vgr$n address 02:76:67:72:00:$(printf %02x $n) mtu $mtu \
            type veth peer name vgrp$n address 02:76:67:72:01:$(printf %02x $n) mtu $mtu; do
            n=$((n + 1))
            [ $n -le 200 ]
          done
          trap '[ $? -eq 0 ] || ip link del vgr$n' EXIT
          ip addr add 198.18.0.1/32 dev vgr$n
          ip link set vgr$n up

          # Adding the route fails if another distro has the address.
          tries=0
          while :; do
            tries=$((tries + 1))
            [ $tries -le 50 ]
            random=$(cut -c1-7 /proc/sys/kernel/random/uuid)
            i=$(( (own & ~(size - 1)) + 1 + 0x$random % (size - 2) ))
            address=$((i >> 24)).$((i >> 16 & 255)).$((i >> 8 & 255)).$((i & 255))
            [ $i -ne $own ] && [ $address != "$gateway" ] || continue
            ! ip route add $address/32 dev vgr$n || break
          done
          echo 1 > /proc/sys/net/ipv4/ip_forward
          echo 1 > /proc/sys/net/ipv4/conf/eth0/proxy_arp

          # Workaround for https://github.com/microsoft/WSL/issues/42661: Windows
          # remembers the MAC address that an address had before the WSL VM
          # restarted, and keeps sending there for some 9 seconds.
          # With arp_notify, Linux announces the addresses of eth0 when its MAC
          # address is set, also when it stays the same. Once WSL has a fix,
          # arp_notify and announce can go.
          echo 1 > /proc/sys/net/ipv4/conf/eth0/arp_notify
          announce() {
            ip addr add $1/32 dev eth0
            ip link set eth0 address $(cat /sys/class/net/eth0/address) || true
            ip addr del $1/32 dev eth0
          }
          announce $address

          ip link set vgrp$n netns $dir/guest
          nsenter --net=$dir/guest sh -exc "
            ip link set vgrp$n name eth0
            ip link set lo up
            ip link set eth0 up
            ip addr add $address/32 dev eth0
            ip route add default via 198.18.0.1 dev eth0 onlink src $address"

          for network in $private; do
            address=${network%%=*}
            # The link of a machine that just stopped can take a moment to go.
            tries=0
            until ip route add $address/32 dev vgr$n; do
              tries=$((tries + 1))
              if [ $tries -gt 50 ]; then
                echo $address > $dir/taken
                exit 1
              fi
              sleep 0.1
            done
            announce $address
            nsenter --net=$dir/guest sh -exc "
              ip addr add $address/32 dev eth0
              ip route replace ${network#*=} via 198.18.0.1 dev eth0 onlink src $address"
          done
          exit 0
        fi

        for systemd in /usr/lib/systemd/systemd /lib/systemd/systemd; do
          [ -x $systemd ] && break
        done
        mkdir -p $dir
        if sh "$0" --set-up-network > @LOG@ 2>&1; then
          echo private > $dir/state
          exec nsenter --net=$dir/guest $systemd "$@"
        fi
        echo shared > $dir/state
        exec $systemd "$@"
      SH

      # Exits with 0 when the distro runs in its own network. Waits for the
      # script above, in case the distro is only just starting.
      CHECK = <<~SH
        [ "$(readlink /sbin/init)" = #{INIT} ] || exit 1
        tries=0
        until [ -s #{DIR}/state ]; do
          tries=$((tries + 1))
          [ $tries -le 50 ] || exit 1
          sleep 0.1
        done
        [ "$(cat #{DIR}/state)" = private ]
      SH

      # Both print "changed" when the distro has to restart.
      SHARED = <<~SH
        if [ "$(readlink /sbin/init)" = #{INIT} ]; then
          set -e
          for systemd in /usr/lib/systemd/systemd /lib/systemd/systemd; do
            [ -x $systemd ] && break
          done
          ln -s $systemd /sbin/init.vagrant
          mv -f /sbin/init.vagrant /sbin/init
          rm -f #{INIT}
          echo changed
        fi
      SH

      def self.private(addresses = [])
        <<~SH
          no() { echo "$*" >&2; exit #{UNSUPPORTED}; }
          [ -d /run/systemd/system ] || no "it does not run systemd"
          case "$(readlink -f /sbin/init)" in
            /usr/lib/systemd/systemd|/lib/systemd/systemd|#{INIT}) ;;
            *) no "its /sbin/init is not systemd" ;;
          esac
          [ -x /usr/lib/systemd/systemd-socket-proxyd ] || [ -x /lib/systemd/systemd-socket-proxyd ] ||
            no "it has no systemd-socket-proxyd"
          for tool in ip sed cut nsenter unshare chroot mount systemd-run; do
            command -v $tool >/dev/null || no "it has no $tool command"
          done
          mode=$(wslinfo --networking-mode 2>/dev/null || echo nat)
          [ "$mode" = nat ] || no "WSL uses the networking mode '$mode', and only 'nat' is supported"

          set -e
          new=$(cat <<'INIT_SCRIPT'
          #{INIT_SCRIPT.sub("@PRIVATE@", addresses.join(" ")).rstrip}
          INIT_SCRIPT
          )
          if [ "$(readlink /sbin/init)" != #{INIT} ] || [ "$(cat #{INIT})" != "$new" ]; then
            mkdir -p #{File.dirname(INIT)}
            printf '%s\\n' "$new" > #{INIT}
            chmod 755 #{INIT}
            ln -s #{INIT} /sbin/init.vagrant
            mv -f /sbin/init.vagrant /sbin/init
            echo changed
          fi
        SH
      end

      # Whether the machine needs a network of its own. WSL already offers every
      # port in the shared one under its own number.
      def self.own?(networks)
        ports(networks).any? { |options| options[:guest].to_i != options[:host].to_i } || private_networks(networks).any?
      end

      def self.ports(networks)
        enabled(networks, :forwarded_port).reject { |options| options[:id].to_s == "ssh" || options[:protocol].to_s == "udp" }
      end

      def self.private_networks(networks)
        enabled(networks, :private_network).select { |options| options[:ip].nil? || subnet(options) }
      end

      # What the script above adds: address=subnet. Without a fixed address,
      # the one that every machine with its own network has is enough.
      def self.addresses(networks)
        private_networks(networks).filter_map { |options| "#{options[:ip]}=#{subnet(options)}" if options[:ip] }
      end

      # nil when it isn't an IPv4 network.
      def self.subnet(options)
        ip = IPAddr.new(options[:ip].to_s)
        return unless ip.ipv4? && options[:ip].to_s !~ %r{/}

        subnet = ip.mask(options[:netmask]&.to_s || "255.255.255.0")
        "#{subnet}/#{subnet.prefix}"
      rescue IPAddr::Error
        nil
      end

      def self.enabled(networks, wanted)
        networks.filter_map { |type, options| options if type == wanted && !options[:disabled] }
      end
      private_class_method :enabled

      # Runs "$@" after the first argument, a user, in the distro's own network.
      # Only root can enter it, so this starts as root and then sets what WSL
      # sets for a user. Unlike su, chroot keeps the terminal and its job
      # control. On one line, as it's an argument of wsl.exe.
      ENTER = <<~'SH'.gsub("@DIR@", DIR).lines.map(&:strip).join(" ").freeze
        user=$1; shift;
        if [ "$user" != root ]; then
          uid=$(id -u "$user") || exit 1;
          entry=$(getent passwd "$user" || grep "^$user:" /etc/passwd);
          home=${entry%:*};
          export USER="$user" LOGNAME="$user" HOME="${home##*:}" SHELL="${entry##*:}";
          export XDG_RUNTIME_DIR=/run/user/$uid DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$uid/bus;
          [ -d "$XDG_RUNTIME_DIR" ] || unset XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS;
          if tty=$(tty); then chown "$user" "$tty"; fi;
          set -- chroot --userspec="$user" / "$@";
        fi;
        exec nsenter --net=@DIR@/guest "$@"
      SH

      LOGIN = 'cd "$HOME" 2>/dev/null || cd /; exec "${SHELL:-/bin/sh}" -l'

      # systemd listens in the shared network, where WSL looks for ports to
      # offer on the Windows localhost, and connects from the distro's own.
      # Both addresses, because `localhost` can mean either in Windows.
      def self.forward(id, host, target)
        <<~SH
          for proxy in /usr/lib/systemd/systemd-socket-proxyd /lib/systemd/systemd-socket-proxyd; do
            [ -x $proxy ] && break
          done
          v6=
          [ ! -e /proc/net/if_inet6 ] || v6=--socket-property=ListenStream=[::1]:#{host}
          systemctl reset-failed #{UNIT}#{id}.socket #{UNIT}#{id}.service 2>/dev/null
          systemd-run --quiet --unit=#{UNIT}#{id} \\
            --description="Port #{host} on Windows to #{target}" \\
            --socket-property=NetworkNamespacePath=#{DIR}/host \\
            --socket-property=ListenStream=127.0.0.1:#{host} $v6 \\
            $proxy #{target}
        SH
      end

      FORWARDED = "systemctl list-units --plain --no-legend --state=active '#{UNIT}*.socket'"
    end
  end
end
