# Local stand-in for the osTicket AMI, built by the same install scripts the
# Image Builder component runs (_modules/image-pipeline/files). Build context:
# repo root. Build with dev/floci/floci.sh, which passes the pinned versions.
FROM public.ecr.aws/amazonlinux/amazonlinux:2023

ARG PHP_STREAM
ARG OSTICKET_MINOR
ARG PLUGINS_REF
ARG PLUGIN_DIRS
ARG PLUGIN_PHARS
ARG WEB_ROOT

# Present on the real AL2023 AMI but not in the container image.
RUN dnf -y install systemd awscli-2 findutils util-linux procps-ng shadow-utils

COPY _modules/image-pipeline/files/ /tmp/osticket-build/
RUN bash /tmp/osticket-build/install-packages.sh
RUN bash /tmp/osticket-build/install-osticket.sh
RUN bash /tmp/osticket-build/install-plugins.sh

# Same layout as the "Configure" step of _modules/image-pipeline/main.tf
# (keep the two in step).
RUN set -e; b=/tmp/osticket-build; \
  sub() { sed "s|__WEB_ROOT__|${WEB_ROOT}|g" "$1"; }; \
  install -d -m 0755 /opt/osticket/bin /etc/osticket; \
  sub $b/osticket-bootstrap.sh >/usr/local/sbin/osticket-bootstrap; \
  chmod 0755 /usr/local/sbin/osticket-bootstrap; \
  install -m 0644 $b/osticket-admin.php /opt/osticket/bin/osticket-admin.php; \
  install -m 0644 $b/cloudwatch-agent.json /opt/osticket/cloudwatch-agent.json; \
  sub $b/osticket-httpd.conf >/etc/httpd/conf.d/osticket.conf; \
  install -m 0644 $b/osticket-php.ini /etc/php.d/90-osticket.ini; \
  install -m 0644 $b/healthz.php ${WEB_ROOT}/healthz.php; \
  chown -R root:apache ${WEB_ROOT}; chmod -R g-w,o-w ${WEB_ROOT}; \
  httpd -t; rm -rf $b; dnf clean all

# Local-only differences: no NFS, no CloudWatch agent, plain HTTP.
RUN install -d /opt/floci-stubs \
  && ln -s /usr/bin/true /opt/floci-stubs/mount \
  && ln -s /usr/bin/true /opt/floci-stubs/mountpoint \
  && ln -sf /usr/bin/true /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  && echo 'session.cookie_secure = 0' >/etc/php.d/99-floci.ini

COPY --chmod=0755 dev/floci/dev-boot.sh /usr/local/sbin/osticket-dev-boot
