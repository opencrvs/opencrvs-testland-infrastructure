#!/usr/bin/env bash
# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# OpenCRVS is also distributed under the terms of the Civil Registration
# & Healthcare Disclaimer located at http://opencrvs.org/license.
#
# Copyright (C) The OpenCRVS Authors located at https://github.com/opencrvs/opencrvs-core/blob/master/AUTHORS.

# Runs on the Ubuntu node, from the cron job /etc/cron.d/opencrvs-reboot-required
# (08:00 on Monday to Friday). While the node needs a restart, it writes one line
# to /var/log/syslog.
# Filebeat sends that file to Elasticsearch, and the Kibana rule "Reboot required"
# reads the line.
#
# Ubuntu creates /var/run/reboot-required when an installed package needs a restart,
# for example a new kernel or libc6. The restart removes the file. The package names
# are in /var/run/reboot-required.pkgs, one on each line.

set -euo pipefail

flag_file=/var/run/reboot-required
packages_file=/var/run/reboot-required.pkgs

# A syslog line has a limit on its length. A node that did not restart for a long time
# can list many kernel packages.
max_packages_length=600

if [ ! -f "$flag_file" ]; then
  exit 0
fi

packages=''
if [ -r "$packages_file" ]; then
  packages=$(sort -u "$packages_file" | tr '\n' ' ')
fi
packages=${packages:-unknown}

logger \
  --tag opencrvs-reboot-required \
  --priority user.warning \
  "System restart required. Packages: ${packages:0:max_packages_length}"
