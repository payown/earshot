"""Replay only a synthetic Places Lab file in disposable Stable Cast storage.
No provider paths are passed to Cast. Windows operators can stage the reply
manually in a separately approved empty test folder, once per trial.
"""
import json
import re
import secrets
import sys
import time
from pathlib import Path
from tempfile import TemporaryDirectory

import stable
from quill.core.podcasts.models import PodcastEpisode, PodcastShow
from quill.core.podcasts.position_sync import remember_position
from quill.core.podcasts.subscriptions import PodcastLibrary
from quill.core.sync import listening_places as lp, subscriptions_sync as subs
from quill.core.sync.places_interchange import sync_interchange


def check(ok, reason):
    if not ok:
        sys.exit(reason)


feed = "https://example.invalid/lp369"
guid = "lp369-pulse"
sub = subs.subscription_id(feed)
episode = lp.episode_id(guid)
source = Path(sys.argv[1])
check(source.stat().st_size < 16384 and source.is_file(), "Expected one small lab file")
raw = source.read_bytes()
data = json.loads(raw)
ios = data["device"]
check(re.fullmatch("[a-f0-9]{8}", ios) and data["format"] == "listening-places/1", "Wrong envelope")
rows = {r["id"]: r for r in data["records"]}
folders = {r.get("name"): key for key, r in rows.items() if key.startswith("folder:")}
check(len(rows) == len(data["records"]) == 5 and set(folders) == {"Trial Root", "Trial Middle", "Trial Leaf"}
      and rows[sub]["feed_url"] == feed and not rows[sub].get("alt_urls")
      and set(rows[sub]["folders"]) == {folders["Trial Root"], folders["Trial Leaf"]}
      and rows[sub]["prefs"]["speed"] == 1.25 and 30000 <= rows[episode]["position_ms"] <= 90000,
      "Expected the unmodified synthetic trial with progress between 30 and 90 seconds")
writer = secrets.token_hex(4)
check(writer != ios, "Writer conflict")
with TemporaryDirectory() as directory:
    base = Path(directory)
    local = base / "private"
    local.mkdir()
    remote = base / "shared"
    peer = lp.device_file_path(remote, ios)
    peer.parent.mkdir(parents=True)
    peer.write_bytes(raw)
    library = PodcastLibrary()

    def sync():
        report = sync_interchange(data_dir=local, remote_dir=remote, device_id=writer,
                                  device_label="Lab", library=library, save_library=lambda _: None,
                                  share_subscriptions=True, include_labels=False)
        check(not report.problems and peer.read_bytes() == raw, "Cast sync error or foreign modification")

    sync()
    check(len(library.shows) == 1 and len(library.folders) == 3, "Check Cast import")
    show = library.shows[0]
    pulse = PodcastEpisode(guid, "Trial Pulse", feed + "/pulse.wav")
    show.episodes.append(pulse)
    sync()
    check(pulse.position_ms == rows[episode]["position_ms"] and library.effective_settings(show).speed == 1.25,
          "Progress or speed mismatch")
    for folder in library.folders:
        parent = library.find_folder(folder.parent_folder_id) if folder.parent_folder_id else None
        print(folder.name, "under", parent.name if parent else "top level")
    time.sleep(1.1)
    remember_position(pulse, 12000)
    library.apply_show_override(show, speed=1.5)
    library.add_show(PodcastShow(id="lab-reply", title="Trial Return", feed_url="https://example.invalid/cast369"))
    sync()
    reply = lp.device_file_path(remote, writer).read_bytes()
    after = {r["id"]: r for r in json.loads(reply)["records"]}
    check(after[episode]["position_ms"] == 12000 and after[sub]["prefs"]["speed"] == 1.5
          and set(after[sub]["folders"]) == set(rows[sub]["folders"])
          and subs.subscription_id("https://example.invalid/cast369") in after, "Reply mismatch")
    check(after[folders["Trial Leaf"]].get("parent") == folders["Trial Middle"]
          and after[folders["Trial Middle"]].get("parent") == folders["Trial Root"],
          "Cast dropped a parent link. Do not publish this reply.")
    sync()
    check(lp.device_file_path(remote, writer).read_bytes() == reply, "Unexpected repeat write")
    with Path(writer + ".json").open("xb") as out:
        out.write(reply)
    print(stable.TAG, "reply", writer + ".json")
