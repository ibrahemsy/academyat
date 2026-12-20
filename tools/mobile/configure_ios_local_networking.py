#!/usr/bin/env python3
"""Permit ATS access to local development services in the generated iOS runner.

This adds NSAllowsLocalNetworking only. It deliberately does not enable
NSAllowsArbitraryLoads, so the application does not gain a blanket HTTP bypass.
"""
from __future__ import annotations

import argparse
import plistlib
from pathlib import Path


def configure(path: Path) -> None:
    if not path.is_file():
        raise SystemExit(f"iOS Info.plist was not found: {path}")
    try:
        data = plistlib.loads(path.read_bytes())
    except (plistlib.InvalidFileException, ValueError) as exc:
        raise SystemExit(f"Could not parse iOS Info.plist: {exc}") from exc
    if not isinstance(data, dict):
        raise SystemExit("iOS Info.plist root must be a dictionary.")

    ats = data.get("NSAppTransportSecurity", {})
    if not isinstance(ats, dict):
        raise SystemExit("NSAppTransportSecurity must be a dictionary.")
    if ats.get("NSAllowsArbitraryLoads") is True:
        raise SystemExit("Refusing to preserve a blanket ATS HTTP exception.")

    ats["NSAllowsLocalNetworking"] = True
    data["NSAppTransportSecurity"] = ats
    path.write_bytes(plistlib.dumps(data, fmt=plistlib.FMT_XML, sort_keys=False))
    print(f"Enabled local-network ATS access in {path}; arbitrary HTTP remains disabled.")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--plist",
        type=Path,
        default=Path("frontend/academiyat_app/ios/Runner/Info.plist"),
        help="Path to generated Runner Info.plist",
    )
    args = parser.parse_args()
    configure(args.plist)


if __name__ == "__main__":
    main()
