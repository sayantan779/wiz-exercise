#!/usr/bin/env python3
"""Set the app image in the Kubernetes manifest for the GitOps pipeline."""

import re
import sys
from pathlib import Path


if len(sys.argv) != 2:
    raise SystemExit("Usage: update_image.py <full-image-name:tag>")

image = sys.argv[1]
manifest = Path("kubernetes/deployment.yaml")
contents = manifest.read_text()
updated, count = re.subn(r"(?m)^(\s*image:\s*).+$", rf"\g<1>{image}", contents, count=1)
if count != 1:
    raise SystemExit(f"Could not find the container image line in {manifest}")
manifest.write_text(updated)
