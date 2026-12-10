"""Ensure the default product actually packages its debug signature."""

import json
import re
import subprocess
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
BUILD_PROFILE = ROOT / 'harmony/build-profile.json5'
EXPECTED_BUNDLE = 'com.splintered.xiaoan'


class SigningProfileTest(unittest.TestCase):
    def test_default_product_uses_debug_profile_for_its_bundle(self):
        text = BUILD_PROFILE.read_text()
        product = text.split('"buildModeSet"', 1)[0]
        self.assertRegex(product, r'"signingConfig"\s*:\s*"default"')
        profile_path = re.search(r'"profile"\s*:\s*"([^"]+)"', text)
        self.assertIsNotNone(profile_path)
        result = subprocess.run(
            ['openssl', 'cms', '-verify', '-inform', 'DER', '-noverify', '-in', profile_path.group(1)],
            capture_output=True, check=True,
        )
        profile = json.loads(result.stdout)
        bundle = profile['bundle-info']
        self.assertEqual(bundle['bundle-name'], EXPECTED_BUNDLE)
        self.assertEqual(profile['type'], 'debug')
        self.assertTrue(profile['debug-info']['device-ids'])


if __name__ == '__main__':
    unittest.main()
