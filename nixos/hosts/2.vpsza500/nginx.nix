{
  networking.firewall.allowedTCPPorts = [
    80
    443
  ];

  security.acme = {
    acceptTerms = true;
    defaults.email = "a.khssnv@gmail.com";
  };

  services.nginx = {
    enable = true;
    recommendedTlsSettings = true;
    recommendedGzipSettings = true;

    streamConfig = ''
      # The public port 443 listener reads SNI from the TLS ClientHello
      # and forwards the encrypted TCP stream to the selected listener.
      map $ssl_preread_server_name $tls_backend {
        dh.sati.khassanov.kz 127.0.0.1:8443;
        # Other names and connections without SNI pass through over WireGuard.
        default 10.201.0.2:443;
      }

      server {
        listen 443;
        listen [::]:443;
        ssl_preread on;
        proxy_pass $tls_backend;
      }
    '';

    virtualHosts."_" = {
      default = true;
      locations."/" = {
        proxyPass = "http://10.201.0.2:80";
        proxyWebsockets = true;
        extraConfig = ''
          # Leave request size limits and upload buffering to the upstream server.
          client_max_body_size 0;
          proxy_request_buffering off;
          proxy_set_header Host $host;
        '';
      };
    };

    virtualHosts."dh.sati.khassanov.kz" = {
      listen = [
        {
          addr = "0.0.0.0";
          port = 80;
        }
        {
          addr = "[::]";
          port = 80;
        }
        {
          # TLS for dh.sati.khassanov.kz terminates on this loopback listener.
          addr = "127.0.0.1";
          port = 8443;
          ssl = true;
        }
      ];
      root = "/var/www/dh.sati.khassanov.kz";
      enableACME = true;
      forceSSL = true;
    };
  };
}
