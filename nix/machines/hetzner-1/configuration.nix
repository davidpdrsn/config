{
  pkgs,
  lib,
  username,
  inputs,
  ...
}: let
  activateDnd = pkgs.writeShellApplication {
    name = "activate-dnd-character-sheet";
    runtimeInputs = [pkgs.nix pkgs.coreutils pkgs.gnugrep pkgs.util-linux pkgs.systemd];
    text = builtins.readFile ../../../scripts/activate-dnd-character-sheet;
  };
  activateDndNext = pkgs.writeShellApplication {
    name = "activate-dnd-next";
    runtimeInputs = [pkgs.coreutils pkgs.file pkgs.util-linux pkgs.systemd pkgs.curl];
    text = builtins.readFile ../../../scripts/activate-dnd-next;
  };
  activateWeddingSite = pkgs.writeShellApplication {
    name = "activate-wedding-site";
    runtimeInputs = [pkgs.coreutils pkgs.file pkgs.util-linux pkgs.systemd pkgs.curl];
    text = builtins.readFile ../../../scripts/activate-wedding-site;
  };
  activateWeddingSeatPlanner = pkgs.writeShellApplication {
    name = "activate-wedding-seat-planner";
    runtimeInputs = [pkgs.coreutils pkgs.file pkgs.util-linux pkgs.systemd pkgs.curl];
    text = builtins.readFile ../../../scripts/activate-wedding-seat-planner;
  };
  obsidianVaultsPull = import ../../lib/obsidian-vaults-pull.nix {
    inherit pkgs username;
  };
  llmAgentPackages = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
  piWrapped = import ../../lib/pi-wrapped.nix {inherit pkgs inputs;};
  # Basic auth is forgotten whenever the browser session ends, so successful
  # requests to a site also get a long-lived cookie that skips the prompt.
  # The service generates the cookie's token into an nginx include, so it never
  # enters the Nix store. Delete the file and restart nginx to rotate it, which
  # signs everyone out.
  authCookie = name: let
    var = builtins.replaceStrings ["-"] ["_"] name;
    nginxVar = suffix: "$" + var + suffix;
    file = "/var/lib/nginx-secrets/${name}-auth.conf";
  in {
    inherit file;
    # Use as auth_basic's realm. A valid cookie turns it into "off".
    realm = nginxVar "_auth_realm";
    # Only add this to locations behind auth; public locations would leak the token.
    setCookie = ''
      add_header Set-Cookie "${var}_auth=${nginxVar "_auth_token"}; Path=/; Max-Age=31536000; Secure; HttpOnly; SameSite=Lax";
    '';
    service = {
      description = "Generate ${name} auth cookie token";
      wantedBy = ["multi-user.target" "nginx.service"];
      before = ["nginx.service"];
      path = [pkgs.coreutils];
      serviceConfig.Type = "oneshot";
      script = ''
        file=${file}
        if [ -e "$file" ]; then
          exit 0
        fi
        token=$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')
        mkdir -p /var/lib/nginx-secrets
        tmp=$(mktemp /var/lib/nginx-secrets/.${name}-auth.XXXXXX)
        cat > "$tmp" <<EOF
        map \$cookie_${var}_auth \${nginxVar "_auth_realm"} {
            default secured;
            "$token" off;
        }
        map \$host \${nginxVar "_auth_token"} {
            default "$token";
        }
        EOF
        chown root:nginx "$tmp"
        chmod 0440 "$tmp"
        mv "$tmp" "$file"
      '';
    };
  };
  dndNextAuth = authCookie "dnd-next";
  tubecastAuth = authCookie "tubecast";
  seatingAuth = authCookie "seating";
  tubecast = inputs.tubecast.packages.${pkgs.stdenv.hostPlatform.system}.default;
  tubecastArgs = "-data-dir /var/lib/tubecast -public-url https://tubecast.davidpdrsn.com";
  proxyHeaders = ''
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
  '';
  # Cloudflare is in front of these sites, so logs and rate limits need the
  # visitor's address. Only trust it from https://www.cloudflare.com/ips/.
  cloudflareRealIp = ''
    real_ip_header CF-Connecting-IP;
    set_real_ip_from 173.245.48.0/20;
    set_real_ip_from 103.21.244.0/22;
    set_real_ip_from 103.22.200.0/22;
    set_real_ip_from 103.31.4.0/22;
    set_real_ip_from 141.101.64.0/18;
    set_real_ip_from 108.162.192.0/18;
    set_real_ip_from 190.93.240.0/20;
    set_real_ip_from 188.114.96.0/20;
    set_real_ip_from 197.234.240.0/22;
    set_real_ip_from 198.41.128.0/17;
    set_real_ip_from 162.158.0.0/15;
    set_real_ip_from 104.16.0.0/13;
    set_real_ip_from 104.24.0.0/14;
    set_real_ip_from 172.64.0.0/13;
    set_real_ip_from 131.0.72.0/22;
    set_real_ip_from 2400:cb00::/32;
    set_real_ip_from 2606:4700::/32;
    set_real_ip_from 2803:f800::/32;
    set_real_ip_from 2405:b500::/32;
    set_real_ip_from 2405:8100::/32;
    set_real_ip_from 2a06:98c0::/29;
    set_real_ip_from 2c0f:f248::/32;
  '';
in {
  imports = [
    ../hetzner/common.nix
    ./hardware.nix
    inputs.website.nixosModules.default
    inputs."dnd-character-sheet".nixosModules.default
  ];

  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/sda";

  networking.hostName = "nix-4gb-nbg1-1";

  # The tailnet name matches the SSH alias rather than the hostname.
  services.tailscale.extraSetFlags = ["--hostname=hetzner-1"];

  systemd.services.obsidian-vaults-pull = obsidianVaultsPull.service;
  systemd.timers.obsidian-vaults-pull = obsidianVaultsPull.timer;

  services.website = {
    enable = true;
    package = inputs.website.packages.${pkgs.stdenv.hostPlatform.system}.default;
    port = 3001;
  };

  services."dnd-character-sheet" = {
    enable = true;
    listenAddress = "127.0.0.1";
    port = 3000;
    charactersDir = "/var/lib/dnd-character-sheet";
    dynamicUser = false;
    # Share access with davidpdrsn via the users group.
    group = "users";
  };

  systemd.services.npc-browser = {
    description = "NPC browser";
    wantedBy = ["multi-user.target"];
    after = ["network.target"];
    serviceConfig = {
      ExecStart = "${inputs."npc-browser".packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/npc-browser --notes-dir /home/${username}/obsidian-vaults/dnd --host 127.0.0.1 --port 3003";
      User = username;
      Group = "users";
      Restart = "on-failure";
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = "read-only";
      ProtectSystem = "strict";
    };
  };

  users.groups.dnd-next = {};
  users.users.dnd-next = {
    isSystemUser = true;
    group = "dnd-next";
  };
  users.groups.wedding-seat-planner = {};
  users.users.wedding-seat-planner = {
    isSystemUser = true;
    group = "wedding-seat-planner";
  };
  users.groups.wedding-site = {};
  users.users.wedding-site = {
    isSystemUser = true;
    group = "wedding-site";
  };
  # GitHub Actions deploys with this key. All it can do is send a binary to
  # activate-wedding-site; there is no shell, port forwarding or other command.
  users.groups.deploy-wedding-site = {};
  users.users.deploy-wedding-site = {
    isSystemUser = true;
    group = "deploy-wedding-site";
    shell = pkgs.bash;
    openssh.authorizedKeys.keys = [
      ''restrict,command="/run/wrappers/bin/sudo -n /run/current-system/sw/bin/activate-wedding-site" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIdZlcqgatvvE3Cxu9zfSf2mnAJ2ZjQeopfvbPRbuBgV wedding-site-github-actions''
    ];
  };
  systemd.tmpfiles.rules = [
    "d /opt/dnd-next 0755 root root -"
    "d /opt/wedding-site 0755 root root -"
    "d /opt/wedding-seat-planner 0755 root root -"
    # Holds the htpasswd file of seating.pedersenlarsen.wedding. It belongs to
    # ${username}, so changing the password needs no root.
    "d /var/lib/seating-auth 0750 ${username} nginx -"
    # `just deploy` in ~/code/gitbutler/butler-hq-announcement-post rsyncs
    # the ButlerHQ page here. Its files aren't part of this config.
    "d /var/www/butlerhq 0755 ${username} users -"
    # `just deploy` in ~/code/tirinor-map does the same with the map of Tirinor.
    "d /var/www/tirinor 0755 ${username} users -"
  ];
  systemd.services.dnd-next = {
    description = "D&D character sheet";
    wantedBy = ["multi-user.target"];
    after = ["network.target"];
    unitConfig.ConditionPathExists = "/opt/dnd-next/dnd-server";
    serviceConfig = {
      ExecStart = "/opt/dnd-next/dnd-server --host 127.0.0.1 --port 3002 --database /var/lib/dnd-next/characters.sqlite";
      User = "dnd-next";
      Group = "dnd-next";
      StateDirectory = "dnd-next";
      StateDirectoryMode = "0700";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 2;
      TimeoutStopSec = 30;
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      CapabilityBoundingSet = "";
    };
  };

  # Tubecast turns YouTube videos into a podcast feed. The worker that
  # downloads them runs on the MacBook, since YouTube blocks datacenter IPs,
  # and connects as this user. Its key can only run the worker's commands.
  users.groups.tubecast = {};
  users.users.tubecast = {
    isSystemUser = true;
    group = "tubecast";
    home = "/var/lib/tubecast";
    # sshd runs the forced command through the user's shell.
    shell = pkgs.bash;
    openssh.authorizedKeys.keys = [
      ''restrict,command="${tubecast}/bin/tubecast ssh-command ${tubecastArgs}" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILaVGTATBv3rucydebfnoQJ845yfsWEb/GIxHVHXN+6I tubecast-worker''
    ];
  };
  systemd.services.tubecast = {
    description = "Tubecast";
    wantedBy = ["multi-user.target"];
    after = ["network.target"];
    serviceConfig = {
      ExecStart = "${tubecast}/bin/tubecast serve ${tubecastArgs} -listen 127.0.0.1:3005";
      User = "tubecast";
      Group = "tubecast";
      StateDirectory = "tubecast";
      StateDirectoryMode = "0700";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 2;
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      CapabilityBoundingSet = "";
    };
  };

  systemd.services.wedding-site = {
    description = "Wedding website";
    wantedBy = ["multi-user.target"];
    after = ["network.target"];
    unitConfig.ConditionPathExists = "/opt/wedding-site/wedding-site";
    environment.PORT = "3004";
    serviceConfig = {
      ExecStart = "/opt/wedding-site/wedding-site";
      User = "wedding-site";
      Group = "wedding-site";
      # Provision these files separately with mode 0600; never put the secrets in Nix.
      LoadCredential = [
        "gmail-app-password:/var/lib/wedding-site-secrets/gmail-app-password"
        "site-passcode:/var/lib/wedding-site-secrets/site-passcode"
      ];
      StateDirectory = "wedding-site";
      StateDirectoryMode = "0700";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 2;
      TimeoutStopSec = 30;
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      CapabilityBoundingSet = "";
    };
  };

  systemd.services.wedding-seat-planner = {
    description = "Wedding seat planner";
    wantedBy = ["multi-user.target"];
    after = ["network.target"];
    unitConfig.ConditionPathExists = "/opt/wedding-seat-planner/wedding-seat-planner";
    environment.PORT = "3006";
    serviceConfig = {
      ExecStart = "/opt/wedding-seat-planner/wedding-seat-planner";
      User = "wedding-seat-planner";
      Group = "wedding-seat-planner";
      StateDirectory = "wedding-seat-planner";
      StateDirectoryMode = "0700";
      UMask = "0077";
      Restart = "on-failure";
      RestartSec = 2;
      TimeoutStopSec = 30;
      NoNewPrivileges = true;
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      ProtectKernelTunables = true;
      ProtectKernelModules = true;
      ProtectControlGroups = true;
      RestrictSUIDSGID = true;
      CapabilityBoundingSet = "";
    };
  };

  environment.systemPackages = [
    activateDnd
    activateDndNext
    activateWeddingSeatPlanner
    activateWeddingSite
    llmAgentPackages.codex
    piWrapped
    # rsync needs itself on both ends; `just deploy` uses it for /var/www.
    pkgs.rsync
    # The Mac backs up the dnd-next database with `sqlite3 .dump`, which reads
    # a consistent snapshot while the service writes to its WAL file.
    pkgs.sqlite
  ];
  security.sudo.extraRules = [
    {
      users = [username];
      commands = [
        {
          command = "/run/current-system/sw/bin/activate-dnd-character-sheet";
          options = ["NOPASSWD"];
        }
        {
          command = "/run/current-system/sw/bin/activate-dnd-next";
          options = ["NOPASSWD"];
        }
        {
          command = "/run/current-system/sw/bin/activate-wedding-seat-planner";
          options = ["NOPASSWD"];
        }
        {
          command = "/run/current-system/sw/bin/activate-wedding-site";
          options = ["NOPASSWD"];
        }
      ];
    }
    {
      # Only the dnd-next user can read its database, so the Mac's backup job
      # dumps it as that user.
      users = [username];
      runAs = "dnd-next";
      commands = [
        {
          command = "/run/current-system/sw/bin/sqlite3 -readonly /var/lib/dnd-next/characters.sqlite .dump";
          options = ["NOPASSWD"];
        }
      ];
    }
    {
      users = ["deploy-wedding-site"];
      commands = [
        {
          command = "/run/current-system/sw/bin/activate-wedding-site";
          options = ["NOPASSWD"];
        }
      ];
    }
  ];

  systemd.services.dnd-next-auth-token = dndNextAuth.service;
  systemd.services.tubecast-auth-token = tubecastAuth.service;
  systemd.services.seating-auth-token = seatingAuth.service;

  systemd.services.dnd-character-sheet = {
    # The first deployment creates this profile. Until then, skip startup.
    unitConfig.ConditionPathExists = "/nix/var/nix/profiles/dnd-character-sheet/bin/website";
    serviceConfig = {
      # Keep the app out of the system closure; deploy it with scripts/deploy-dnd.
      ExecStart = lib.mkForce "/nix/var/nix/profiles/dnd-character-sheet/bin/website";
      StateDirectory = "dnd-character-sheet";
      StateDirectoryMode = "0770";
      User = "dnd-character-sheet";
      Group = "users";
    };
  };

  services.nginx = {
    enable = true;
    # The x86 default (64) is too small for the 64-character auth cookie tokens.
    mapHashBucketSize = 128;
    appendHttpConfig = ''
      include ${dndNextAuth.file};
      include ${tubecastAuth.file};
      include ${seatingAuth.file};

      # These files of the map of Tirinor have a hash in their address, so what
      # is at one never changes. Everything else is checked on every visit,
      # also what is missing, or Cloudflare keeps serving that after a deploy.
      map "$status $request_uri" $tirinor_cache {
        default "no-cache";
        "~^(200|304) /tirinor/(assets/|(textures|world)/[^?]+\?[0-9a-f]+$)" "public, max-age=31536000, immutable";
      }
    '';
    virtualHosts = {
      # dnd-next was served here before it replaced dnd-character-sheet.
      "dnd-next.davidpdrsn.com" = {
        enableACME = true;
        forceSSL = true;
        globalRedirect = "dnd.davidpdrsn.com";
      };
      "dnd.davidpdrsn.com" = {
        extraConfig = ''
          gzip on;
          gzip_vary on;
          gzip_types text/css application/javascript application/json image/svg+xml;

          auth_basic ${dndNextAuth.realm};
          auth_basic_user_file /var/lib/nginx-secrets/htpasswd;
        '';
        enableACME = true;
        forceSSL = true;
        locations."~ \\.(css|js)$" = {
          proxyPass = "http://127.0.0.1:3002";
          extraConfig = ''
            # These assets are public, including requests from signed-in browsers.
            auth_basic off;
            proxy_set_header Authorization "";
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
          '';
        };
        locations."= /characters/import" = {
          proxyPass = "http://127.0.0.1:3002";
          extraConfig =
            ''
              # Allow the app's 32 MiB ZIP limit plus multipart form overhead.
              client_max_body_size 33m;
              proxy_set_header Host $host;
              proxy_set_header X-Real-IP $remote_addr;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Proto $scheme;
            ''
            + dndNextAuth.setCookie;
        };
        locations."/" = {
          proxyPass = "http://127.0.0.1:3002";
          extraConfig =
            ''
              proxy_set_header Host $host;
              proxy_set_header X-Real-IP $remote_addr;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Proto $scheme;
            ''
            + dndNextAuth.setCookie;
        };
      };
      "www.pedersenlarsen.wedding" = {
        enableACME = true;
        forceSSL = true;
        globalRedirect = "pedersenlarsen.wedding";
      };
      "pedersenlarsen.wedding" = {
        extraConfig =
          ''
            gzip on;
            gzip_vary on;
            gzip_types text/css text/javascript image/svg+xml;
          ''
          + cloudflareRealIp;
        enableACME = true;
        forceSSL = true;
        locations."/" = {
          proxyPass = "http://127.0.0.1:3004";
          extraConfig = ''
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Proto $scheme;
          '';
        };
      };
      "seating.pedersenlarsen.wedding" = {
        enableACME = true;
        forceSSL = true;
        # The user is "wedding". The password's hash stays out of this repo. To
        # set a new one, run this on the server:
        #   nix run nixpkgs#openssl -- passwd -6 | sed 's/^/wedding:/' > /var/lib/seating-auth/htpasswd
        extraConfig =
          ''
            gzip on;
            gzip_vary on;
            gzip_types text/css text/javascript application/json;

            auth_basic ${seatingAuth.realm};
            auth_basic_user_file /var/lib/seating-auth/htpasswd;
          ''
          + cloudflareRealIp;
        locations."/" = {
          proxyPass = "http://127.0.0.1:3006";
          extraConfig = proxyHeaders;
        };
        # Only the page sets the cookie. Cloudflare can cache CSS and JS, and
        # must never cache the token.
        locations."= /" = {
          proxyPass = "http://127.0.0.1:3006";
          extraConfig = proxyHeaders + seatingAuth.setCookie;
        };
      };
      # DNS only in Cloudflare: Overcast's crawler fetches the feed, and the
      # audio files are too big for Cloudflare's proxy.
      "tubecast.davidpdrsn.com" = {
        enableACME = true;
        forceSSL = true;
        # The password is in 1Password as "tubecast.davidpdrsn.com". It's 32
        # random characters. Its htpasswd file is installed by hand, root:nginx
        # with mode 0440, so the hash stays out of this repo.
        extraConfig = ''
          auth_basic ${tubecastAuth.realm};
          auth_basic_user_file /var/lib/nginx-secrets/tubecast-htpasswd;
        '';
        locations."/" = {
          proxyPass = "http://127.0.0.1:3005";
          extraConfig = proxyHeaders + tubecastAuth.setCookie;
        };
        # The feed, artwork and audio for podcast apps. Their URLs hold a
        # secret token instead.
        locations."/public/" = {
          proxyPass = "http://127.0.0.1:3005";
          extraConfig =
            ''
              auth_basic off;
              # Stream audio files instead of spooling them to disk first.
              proxy_buffering off;
            ''
            + proxyHeaders;
        };
      };
      "npc.davidpdrsn.com" = {
        enableACME = true;
        forceSSL = true;
        basicAuthFile = "/var/lib/nginx-secrets/htpasswd";
        locations = {
          "/" = {
            proxyPass = "http://127.0.0.1:3003";
            extraConfig = ''
              proxy_set_header Host $host;
              proxy_set_header X-Real-IP $remote_addr;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Proto $scheme;
            '';
          };
        };
      };
      "davidpdrsn.com" = {
        enableACME = true;
        forceSSL = true;
        locations = {
          # The page finds its files by relative URL, so it needs the slash.
          "= /butlerhq".return = "301 /butlerhq/";
          "/butlerhq/" = {
            alias = "/var/www/butlerhq/";
            extraConfig = ''
              # Cloudflare caches images, CSS and JS by extension. Make it
              # check back so a deploy shows up right away. `always` covers
              # 404s too, or Cloudflare keeps serving them after a deploy.
              add_header Cache-Control "no-cache" always;
            '';
          };
          "= /tirinor".return = "301 /tirinor/";
          "/tirinor/" = {
            alias = "/var/www/tirinor/";
            extraConfig = ''
              add_header Cache-Control $tirinor_cache always;
              # For people who get the link, not for search engines.
              add_header X-Robots-Tag "noindex" always;
            '';
          };
          "/" = {
            proxyPass = "http://127.0.0.1:3001";
            extraConfig = ''
              proxy_set_header Host $host;
              proxy_set_header X-Real-IP $remote_addr;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Proto $scheme;
            '';
          };
        };
      };
    };
  };

  security.acme = {
    acceptTerms = true;
    defaults.email = "david.pdrsn@gmail.com";
  };

  # htpasswd managed manually on the server:
  #   nix-shell -p apacheHttpd --run "sudo htpasswd -Bc /var/lib/nginx-secrets/htpasswd ollie"
  #   sudo chown root:nginx /var/lib/nginx-secrets/htpasswd
  #   sudo chmod 0440 /var/lib/nginx-secrets/htpasswd
  # Rotate the dnd-next auth cookie, signing everyone out:
  #   sudo rm /var/lib/nginx-secrets/dnd-next-auth.conf && sudo systemctl restart nginx

  networking.firewall.allowedTCPPorts = [22 80 443];

  # Run generic Linux binaries, such as the GitButler CLI from its install script.
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib
      stdenv.cc.libc
    ];
  };
}
