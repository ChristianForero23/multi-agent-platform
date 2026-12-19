#!/usr/bin/env python3
"""manage_users.py — CLI to manage users of the WOODGROVE agent.

Usage:
    python manage_users.py --add <username> --password <pwd>
    python manage_users.py --list

The script loads the current USERS_JSON value from the environment (if any),
adds the new user with a bcrypt hash (cost factor 12) and writes the new
USERS_JSON value to stdout, ready to paste into Application Settings.
"""
from __future__ import annotations

import argparse
import json
import os
import sys


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Manage users of the WOODGROVE RAG agent."
    )
    parser.add_argument("--add", metavar="USERNAME", help="Add a user")
    parser.add_argument("--password", metavar="PASSWORD", help="Plain-text password")
    parser.add_argument("--list", action="store_true", help="List registered users")
    args = parser.parse_args()

    # Load current USERS_JSON from env
    raw = os.environ.get("USERS_JSON", "{}")
    try:
        users: dict[str, str] = json.loads(raw)
    except json.JSONDecodeError:
        users = {}

    if args.list:
        print("Registered users:")
        for username in users:
            print(f"  - {username}")
        return

    if args.add:
        try:
            import bcrypt  # type: ignore[import]
        except ImportError:
            print("ERROR: bcrypt is not installed. Run: pip install bcrypt", file=sys.stderr)
            sys.exit(1)

        if not args.password:
            print("ERROR: --password is required when using --add.", file=sys.stderr)
            sys.exit(1)

        username = args.add.strip().lower()
        password_hash = bcrypt.hashpw(
            args.password.encode("utf-8"),
            bcrypt.gensalt(rounds=12),
        ).decode("utf-8")

        users[username] = password_hash
        new_users_json = json.dumps(users, ensure_ascii=False)

        print(f"\nUser '{username}' added.")
        print("\nNew value for Application Settings / .env:")
        print(f"\nUSERS_JSON={new_users_json}\n")
        return

    parser.print_help()


if __name__ == "__main__":
    main()
