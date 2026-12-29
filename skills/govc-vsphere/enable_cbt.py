#!/usr/bin/env python3
"""Enable CBT (config.changeTrackingEnabled) on a vSphere VM.

Usage: enable_cbt.py <vm-name>
Env:   GOVC_URL (may embed user:password), GOVC_USERNAME, GOVC_PASSWORD,
       GOVC_INSECURE (true or 1), GOVC_TLS_CA_CERTS, [GOVC_DATACENTER]

Idempotent: prints the current CBT state first and exits without reconfiguring
if CBT is already enabled. Requires `python3 -m pip install pyvmomi`.
"""
import os
import ssl
import sys
from urllib.parse import unquote, urlparse

from pyVim.connect import Disconnect, SmartConnect
from pyVim.task import WaitForTask
from pyVmomi import vim


def main() -> int:
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <vm-name>", file=sys.stderr)
        return 2

    url = os.environ["GOVC_URL"]
    parsed = urlparse(url if "//" in url else f"//{url}", scheme="https")
    host = parsed.hostname or ""
    port = parsed.port or (80 if parsed.scheme == "http" else 443)
    # Credentials may be embedded in GOVC_URL (user:pass@host), like govc;
    # GOVC_USERNAME / GOVC_PASSWORD are the fallback.
    user = unquote(parsed.username or "") or os.environ.get("GOVC_USERNAME", "")
    password = unquote(parsed.password or "") or os.environ.get("GOVC_PASSWORD", "")
    if not host:
        print("GOVC_URL does not contain a host", file=sys.stderr)
        return 2
    if not user or not password:
        print("credentials not found in GOVC_URL or "
              "GOVC_USERNAME/GOVC_PASSWORD", file=sys.stderr)
        return 2
    # govc accepts both 'true' and '1'
    insecure = os.environ.get("GOVC_INSECURE", "false").lower() in ("1", "true")

    ctx = ssl.create_default_context()
    if insecure:
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
    else:
        # load custom CA certs, same as govc's GOVC_TLS_CA_CERTS
        ca_certs = os.environ.get("GOVC_TLS_CA_CERTS", "")
        for path in filter(None, ca_certs.split(os.pathsep)):
            try:
                ctx.load_verify_locations(cafile=path)
            except (OSError, ssl.SSLError) as e:
                print(f"warning: could not load CA cert {path!r}: {e}",
                      file=sys.stderr)

    si = SmartConnect(protocol=parsed.scheme, host=host, port=port,
                      path=parsed.path or "/sdk", user=user, pwd=password,
                      sslContext=ctx)
    try:
        content = si.RetrieveContent()

        # scope the lookup to GOVC_DATACENTER when set (like govc), and
        # refuse ambiguous names so we never reconfigure the wrong VM
        dc_name = os.environ.get("GOVC_DATACENTER", "").strip()
        if dc_name:
            dc = next((d for d in content.rootFolder.childEntity
                       if isinstance(d, vim.Datacenter) and d.name == dc_name), None)
            if dc is None:
                print(f"Datacenter {dc_name!r} not found", file=sys.stderr)
                return 1
            root = dc.vmFolder
        else:
            root = content.rootFolder

        view = content.viewManager.CreateContainerView(
            root, [vim.VirtualMachine], True)
        try:
            matches = [v for v in view.view if v.name == sys.argv[1]]
        finally:
            view.Destroy()

        if not matches:
            scope = f" in datacenter {dc_name!r}" if dc_name else ""
            print(f"VM {sys.argv[1]!r} not found{scope}", file=sys.stderr)
            return 1
        if len(matches) > 1:
            print(f"VM name {sys.argv[1]!r} is ambiguous: {len(matches)} matches; "
                  "refusing to reconfigure", file=sys.stderr)
            return 1
        vm = matches[0]

        current = vm.config.changeTrackingEnabled
        print(f"{vm.name}: config.changeTrackingEnabled = {current}")
        if current:
            print("CBT already enabled; nothing to do")
            return 0

        spec = vim.vm.ConfigSpec()
        spec.changeTrackingEnabled = True
        WaitForTask(vm.ReconfigVM_Task(spec))
        print(f"CBT enabled on {vm.name}: "
              f"config.changeTrackingEnabled = {vm.config.changeTrackingEnabled}")
        return 0
    finally:
        Disconnect(si)


if __name__ == "__main__":
    sys.exit(main())
