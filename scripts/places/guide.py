"""Compare the November case expectations with Stable Cast's local source."""
from datetime import datetime, timezone
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
import stable
from quill.core.sync import listening_places as lp, subscriptions_sync as subs
from quill.core.sync.places_interchange import sync_interchange
from quill.core.podcasts.subscriptions import PodcastLibrary

now = "2026-12-28T23:20:00Z"
old = "2026-12-28T23:19:00Z"
episode = lp.episode_id(" guid ")
assert episode == "episode:4b565f53a6d8d395"
assert lp.CONFLICT_GAP_MS == 300_000
for left, right, local_time, remote_time, wins, conflicts in [
    (2400, 2408, old, now, True, 0), (2400, 3120, old, now, True, 1),
    (2400, 3120, now, old, False, 0), (2400, 2401, now, now, True, 0),
    (2400, 2401, "", "", True, 0), (2400, 2401, now, "", False, 0)
]:
    local = lp.PlaceRecord(episode, left * 1000, updated_at=local_time)
    remote = lp.PlaceRecord(episode, right * 1000, updated_at=remote_time)
    merged, report = lp.merge_records({episode: local}, {episode: remote})
    assert merged[episode] == (remote if wins else local) and len(report) == conflicts

def file(device, stamp, position=80):
    return lp.DeviceFile.from_dict(dict(format=lp.FORMAT_ID, device=device, app="synthetic", written_at=now,
        records=[dict(id=episode, position_ms=position, duration_ms=100, played=False, updated_at=stamp)]))

files = [file("abcde001", old), file("abcde002", now, 12), file("abcde003", old)]
assert lp.remote_view(files)[episode].position_ms == 12
assert lp.remote_view(list(reversed(files)))[episode].position_ms == 12
record = lp.PlaceRecord(episode, 250, updated_at=old)
removed = lp.PlaceRecord(episode, updated_at=now, deleted=True)
assert lp.merge_records({episode: record}, {episode: removed})[0][episode].deleted
assert lp.merge_records({episode: record}, {})[0][episode] == record
assert file("abcde004", now, 200).records[0].position_ms == 100
assert lp.PlaceRecord.from_dict(dict(id=episode, position_ms=0, played=True, updated_at=now)).played
assert lp.guard_clock_skew(record, now).updated_at == "2026-12-28T23:20:01Z"
assert subs.subscription_id(" HTTPS://Feeds.Example.com:443/Show/?a=1#x ") == "sub:c411762416eb5a9a"

with TemporaryDirectory() as tmp:
    root = Path(tmp)
    target = lp.device_file_path(root, "aaaaaaaa")
    target.parent.mkdir(parents=True)
    for device, payload in [
        ("aaaaaaa1", b'{"format":"listening-places/2","records":[]}'),
        ("aaaaaaa2", b" " * (3 * 1024 * 1024)), ("aaaaaaa3", b"{"),
        ("aaaaaaa4", json.dumps(dict(format=lp.FORMAT_ID, device="aaaaaaa4", app="synthetic",
                                 written_at="2026-06-11T23:20:00Z", records=[])).encode()),
        ("aaaaaaa5", json.dumps(dict(format=lp.FORMAT_ID, device="aaaaaaa5", app="synthetic",
                                 written_at=old, records=[dict(id=episode, position_ms=9, duration_ms=10,
                                 played=False, updated_at="2026-12-31T23:20:00Z")])).encode())
    ]:
        lp.device_file_path(root, device).write_bytes(payload)
    problems = []
    peers = lp.read_other_devices(root, "aaaaaaaa", problems=problems, now=datetime(2026, 12, 28, 23, 20, tzinfo=timezone.utc))
    assert len(problems) == 5 and len(peers) == 1 and peers[0].records[0].updated_at == old
    def write():
        return lp.write_device_file(root, device_id="aaaaaaaa", device_label="Synthetic", app="synthetic",
                                    records=[record], now=now)
    assert write() and not write()
    doc = json.loads(target.read_bytes())
    doc["records"][0]["position_ms"] = 999
    edit = json.dumps(doc).encode()
    target.write_bytes(edit)
    try:
        write()
        raise AssertionError("Overwrote external edit")
    except lp.ListeningPlacesWriteError:
        assert target.read_bytes() == edit

with TemporaryDirectory() as tmp:
    root = Path(tmp)
    local, remote = root / "local", root / "remote"
    local.mkdir()
    peer = lp.device_file_path(remote, "a1b2c3d4")
    peer.parent.mkdir(parents=True)
    payload = Path(sys.argv[1]).read_bytes()
    returned = json.loads(payload)
    assert returned["device"] == "a1b2c3d4" and len(returned["records"]) == 1
    assert returned["records"][0]["feed_url"] == "https://example.org/clean"
    peer.write_bytes(payload)
    library = PodcastLibrary()
    with patch.object(subs, "_now", return_value=now), patch.object(lp, "_now", return_value=now):
        sync_interchange(data_dir=local, remote_dir=remote, device_id="1234abcd", device_label="Synthetic",
                         library=library, save_library=lambda _: None, share_subscriptions=True)
    response = json.loads(lp.device_file_path(remote, "1234abcd").read_bytes())
    assert len(library.shows) == 1 and response["records"][0]["shelf_rank"] == 17
    assert peer.read_bytes() == payload and "token_index" not in response["records"][0]
print(stable.TAG, "playback, guard, malformed-file handling, clock, identity and reviewed unknown field passed")
