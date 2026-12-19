import unittest
from unittest.mock import patch

import app


def frame(payload, stream=1):
    return bytes([stream, 0, 0, 0]) + len(payload).to_bytes(4, "big") + payload


class DemuxTest(unittest.TestCase):
    def test_frames(self):
        raw = frame(b"hello ") + frame(b"world", stream=2)
        self.assertEqual(app.demux(raw), b"hello world")

    def test_empty_and_truncated(self):
        self.assertEqual(app.demux(b""), b"")
        self.assertEqual(app.demux(b"\x01\x00"), b"")


class ReadyTest(unittest.TestCase):
    def _containers(self):
        return [{"Id": "abc", "Labels": {"com.docker.compose.service": "tailscale"}}]

    def test_healthy(self):
        with patch.object(app, "project_containers", return_value=self._containers()), \
             patch.object(app, "api", return_value=(200, b'{"State":{"Health":{"Status":"healthy"}}}')):
            self.assertTrue(app.tailscale_healthy())

    def test_not_healthy(self):
        with patch.object(app, "project_containers", return_value=self._containers()), \
             patch.object(app, "api", return_value=(200, b'{"State":{"Health":{"Status":"starting"}}}')):
            self.assertFalse(app.tailscale_healthy())

    def test_no_tailscale_container(self):
        with patch.object(app, "project_containers", return_value=[]):
            self.assertFalse(app.tailscale_healthy())


if __name__ == "__main__":
    unittest.main()
