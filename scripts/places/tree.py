"""Cast creates the hierarchy. Its state carries a second membership."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
import json
import sys
import stable
from quill.core.podcasts.models import PodcastFolder, PodcastShow
from quill.core.podcasts.subscriptions import PodcastLibrary
from quill.core.sync import subscriptions_sync as subs, listening_places as lp
from quill.core.sync.places_interchange import sync_interchange

out = Path(sys.argv[1])
url = "https://example.org/feed"
sub = subs.subscription_id(url)
with TemporaryDirectory() as tmp:
    base = Path(tmp)
    local, remote = base / "cast", base / "remote"
    local.mkdir()
    remote.mkdir()
    library = PodcastLibrary()
    for key, name, parent in [("leaf", "Early", "middle"), ("middle", "Talk", "root"), ("root", "Radio", None)]:
        library.folders.append(PodcastFolder(id=key, name=name, parent_folder_id=parent))
    show = PodcastShow(id="synthetic", title="Synthetic", feed_url=url, folder_id="leaf")
    assert library.add_show(show)
    library.apply_show_override(show, speed=1.25)
    # Cast only stores one native membership. Exercise the actual carried bag.
    state = subs._load_state(local)
    state["carried"][sub] = {"folders": [subs._folder_record_id("root")]}
    subs._save_state(local, state)

    def sync():
        with patch.object(subs, "_now", return_value="2026-12-26T09:00:00Z"), \
             patch.object(lp, "_now", return_value="2026-12-26T09:00:00Z"):
            sync_interchange(data_dir=local, remote_dir=remote, device_id="1234abcd", device_label="Synthetic",
                             library=library, save_library=lambda _: None, share_subscriptions=True)
        return lp.device_file_path(remote, "1234abcd")

    file = sync()
    original = file.read_bytes()
    rows = json.loads(original)["records"]
    assert [r["name"] for r in rows if "name" in r] == ["Early", "Talk", "Radio"]
    assert len(next(r for r in rows if r["id"] == sub)["folders"]) == 2
    assert sync().read_bytes() == original
    (out / "cast-tree.json").write_bytes(original)
    print(stable.TAG, "child first, three levels, two memberships, no-op replay passed")
    if len(sys.argv) > 2:
        wire = Path(sys.argv[2]).read_bytes()
        android = json.loads(wire)
        assert android["device"] == "abcdef12"
        peer = lp.device_file_path(remote, "abcdef12")
        peer.write_bytes(wire)
        imported = {r["id"]: r for r in android["records"]}
        leaf = subs._folder_record_id("leaf")
        assert imported[leaf]["name"] == "Late" and len(imported[sub]["folders"]) == 2
        assert imported[leaf]["parent"] == subs._folder_record_id("middle")
        assert imported[subs._folder_record_id("middle")]["parent"] == subs._folder_record_id("root")
        after = sync().read_bytes()
        assert leaf in subs._load_state(local)["carried"]
        assert peer.read_bytes() == wire and sync().read_bytes() == after
        assert len(library.shows) == 1 and len(library.folders) == 3
        assert library.find_folder("leaf").name == "Early"
        print("Wire rename Late verified. Stable retained Early on its existing mapped folder. Replay unchanged.")
