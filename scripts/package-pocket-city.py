#!/usr/bin/env python3
"""Package the reviewed Pocket City web runtime for the native iOS resource server."""
import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import shlex
import sys
from datetime import datetime
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / 'Prototypes/TaipeiPocketCity'
sys.dont_write_bytecode = True
sys.path.insert(0, str(WEB))
import prepare_data

MODULE = re.compile(r"""(?:\bfrom\s*|\bimport\s*|\bnew URL\(\s*)['"](\.{1,2}/[^'"?\s]+?\.m?js)(?:\?[^'"]*)?['"]""")
STARTUP = ('districts.geojson', 'survey-index.json', 'landmark-101.json',
           'city-streets/index.json', 'city170-material.png', 'city-place-index.json.gz')


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def local_reference_pins(native, projection):
    """Debug-only place identity, never an expired feed or cached post content."""
    if native.get('schemaVersion') != 1 or projection.get('schemaVersion') != 1:
        raise ValueError('Invalid local reference input')
    def date(value):
        return datetime.fromisoformat(value.replace('Z', '+00:00')).timestamp() * 1000
    blocked, deadlines, branches = set(), {}, {}
    for post in native['posts']:
        identity = post['id']
        if post.get('visibility') != 'public' or post.get('locationEvidence') != 'reviewed_match':
            blocked.add(identity)
        if post.get('visibleUntil') is not None:
            deadlines[identity] = min(deadlines.get(identity, float('inf')), date(post['visibleUntil']))
        place = post['place']
        branches.setdefault((place['provider'], place['providerPlaceID']), []).append(post)
    rows = []
    ids = [row['placeId'] for row in projection.get('venues', []) + projection.get('verifiedPins', [])]
    for pin in projection.get('verifiedPins', []):
        key = (pin.get('provider'), pin.get('providerPlaceID'))
        posts = [p for p in branches.get(key, []) if p['id'] not in blocked]
        if not posts or pin.get('method') != 'verified_savvy_location' or ids.count(pin['placeId']) != 1:
            continue
        # Only the exact pre-existing provider-scoped pin; no name/nearby inference.
        if pin['placeId'] != 'savvy/' + key[0] + '/' + key[1]:
            continue
        if any(pin['point'] != [p['place']['longitude'], p['place']['latitude']] for p in posts):
            continue
        cutoff = max(deadlines.get(p['id'], float('inf')) for p in posts)
        row = {k: pin[k] for k in ('placeId', 'point', 'name', 'detail', 'district', 'category', 'categoryLabel')}
        row['referenceExpiresAt'] = None if cutoff == float('inf') else cutoff
        rows.append(row)
    return {'schemaVersion': 1, 'scope': 'local_reviewed_place_identities', 'pins': rows}


def taipei200_pack_names(index):
    rows = index['packs']
    ids = [row['id'] for row in rows]
    if (index.get('size') != 200 or index.get('crs') != 'EPSG:3826' or not ids
            or not all(isinstance(i, str) and re.fullmatch(r'[0-9]+_[0-9]+', i) for i in ids)
            or len(set(ids)) != len(ids) or not all(type(r['cells']) is int and r['cells'] > 0 for r in rows)
            or sum(r['cells'] for r in rows) != index.get('cells')):
        raise ValueError('Invalid Taipei 200m pack index')
    return [i + '.json.gz' for i in ids]


def runtime_paths():
    """Positive list; authoring inputs, local credentials and shared-post exports never enter the bundle."""
    paths = set()

    def include(name):
        candidate = WEB / name
        real = candidate.resolve()
        if not real.is_relative_to(WEB) or real != candidate or not real.is_file():
            raise ValueError(f'Missing or invalid public map asset: {name}')
        paths.add(name)
        return real

    def document(name):
        return json.loads(include(name).read_text())

    for path in ('index.html', 'style.css', 'free-camera.css', 'assets/pocket-survey/facades.png', 'assets/pocket-survey/facades.json', 'taipei101-indoor.css', 'assets/icon.png', 'assets/maplibre-gl.css',
                 'assets/MapLibre-LICENSE.txt', 'assets/Pocket-City-LICENSE.txt', 'assets/base-style.json',
                 'assets/xinyi-ridge-relief.png', 'assets/xinyi-ridge-woods.json.gz',
                 'assets/taipei-road-bridges.json.gz', 'assets/songshan-river-meadow.json.gz', 'assets/taipei-arcade-floors.json.gz', 'assets/taipei-river-art.json.gz',
                 'assets/taipei-tree-canopies.json.gz', 'assets/taipei-streetlights.json.gz',
                 'assets/taipei101-single-ground.png', 'assets/taipei101-pocket-city-ink.bin.gz', 'assets/taipei101-pocket-city.bin.gz',
                 'assets/taipei-songyan-factory.bin.gz', 'assets/taipei-songyan-factory-terrain.png',
                 'assets/taipei-songyan-waterfront.bin.gz', 'assets/taipei-eslite-songyan.bin.gz'):
        include(path)
    for key in document('assets/taipei-street-grade/index.json'):
        if not re.fullmatch(r'[0-9]{5}/[0-9]{4}', key):
            raise ValueError(f'Invalid Taipei street terrain tile: {key}')
        include(f"assets/taipei-street-grade/14-{key.replace('/', '-')}.png")
    for mode in ('cloudy', 'drizzle', 'rain'):
        include(f'assets/taipei101-ground-{mode}.png')
    for district in ('xinyi', 'songshan', 'daan', 'zhongshan', 'datong', 'wanhua',
                     'zhongzheng', 'shilin', 'beitou', 'neihu', 'nangang', 'wenshan'):
        include(f'assets/{district}-street-ground.json.gz')
    street_scenes = 'assets/taipei200/'
    for name in taipei200_pack_names(document(street_scenes + 'index.json')):
        include(street_scenes + name)
    include(street_scenes + 'grid.json.gz')
    facade_classes='assets/pocket-survey/classes/'
    class_ids=document(facade_classes+'index.json')['tiles']
    if (len(class_ids)!=len(set(class_ids)) or not class_ids or
            not all(isinstance(i,str) and re.fullmatch(r'[0-9]+_[0-9]+',i) for i in class_ids)):
        raise ValueError('Invalid Pocket City facade class index')
    for key in class_ids:
        include(facade_classes+key+'.bin.gz')
    # Start from the iOS entry point and follow static ESM and module-worker references.
    modules = ['app.js', 'assets/maplibre-gl-worker.mjs']
    while modules:
        name = modules.pop()
        if name in paths:
            continue
        text = include(name).read_text()
        for ref in MODULE.findall(text):
            dest = ((WEB / name).parent / ref).resolve()
            modules.append(dest.relative_to(WEB).as_posix())

    for photo in place_photo_catalog():
        include('assets/place-photos/' + photo['file'])
    for row in document('cities/catalog.json'):
        for filename in ('scene.json', 'map-mesh.json', 'map-mesh.bin'):
            include(f'cities/{row["id"]}/{filename}')
    tiles = document('cities/map-tiles/index.json')
    for x, y in tiles['tiles']:
        for ext in ('pbf', 'png'):
            include(f'cities/map-tiles/{x}-{y}.{ext}')
    for z in range(tiles['overviewMaxZoom'] + 1):
        for x in range(2**z):
            for y in range(2**z):
                include(f'cities/map-tiles/overview/{z}-{x}-{y}.pbf')
    region = 'cities/map-tiles/taipei-bundled/'
    for name in regional_tile_names(document(region + 'index.json')):
        include(region + name)
    for filename in ('cells.json', 'town-index.json', 'townships.geojson.gz', 'places/names.json.gz',
                     'scenery/places.geojson.gz', 'scenery/river-search.json.gz',
                     'scenery/rivers.geojson.gz', 'scenery/waters.geojson.gz'):
        include('taiwan/' + filename)
    for directory in ('places', 'streets', 'materials'):
        for key in document(f'taiwan/{directory}/index.json')['tiles']:
            include(f'taiwan/{directory}/{key}.json.gz')
    for directory in ('relief', 'mountains', 'taipei-relief'):
        root = f'taiwan/{directory}'
        js = include(f'{root}/index.js').read_text()
        relief = json.loads(js.split('export default', 1)[1].strip().rstrip(';'))
        for sheet in relief.get('sheets', []):
            include(f'{root}/{sheet["name"]}.webp')
        for tile in relief['dem']:
            include(f'{root}/dem/{tile}.png')
    return sorted(paths)


def place_photo_catalog():
    """One JSON-compatible ESM catalog serves both map pins and native Saved cards."""
    text = (WEB / 'place-photo-data.js').read_text().strip()
    if not text.startswith('export default ') or not text.endswith(';'):
        raise ValueError('Invalid public photo catalog module')
    rows = json.loads(text[len('export default '):-1])
    ids = set()
    for row in rows:
        if (not re.fullmatch(r'poi/(node|way|relation)/[0-9]+', row['id'])
                or row['id'] in ids or not re.fullmatch(r'[\w-]+\.jpg', row['file'])
                or not all(type(row[k]) is int and 0 < row[k] <= 20000 for k in ('width', 'height'))
                or not all(isinstance(row[k], str) and row[k].strip() for k in ('alt', 'credit', 'commonsFile'))):
            raise ValueError('Invalid public photo catalog entry')
        ids.add(row['id'])
    return rows


def inventory(directory):
    """Fast output validity check. File identities survive hard-link staging and directory renames."""
    result = {}
    pending = [directory] if directory.exists() else []
    while pending:
        with os.scandir(pending.pop()) as entries:
            for entry in entries:
                path = Path(entry.path)
                if entry.is_dir(follow_symlinks=False):
                    pending.append(path)
                    continue
                key = path.relative_to(directory).as_posix()
                st = entry.stat(follow_symlinks=False)
                # Never traverse a stale symlink in a build product.
                result[key] = ['link'] if entry.is_symlink() else [st.st_ino, st.st_size, st.st_mtime_ns]
    return result


def include_pocket_city(environ=None):
    env = os.environ if environ is None else environ
    return env.get('SAVVY_INCLUDE_POCKET_CITY', '').strip() == '1'


def resolve_output_and_cache(output):
    if output.name != 'PocketCity' or output.is_symlink():
        raise ValueError('The output must be the PocketCity resource directory')
    output = output.resolve()
    if output.is_relative_to(WEB) or WEB.is_relative_to(output):
        raise ValueError('Output overlaps the map source tree')
    output.parent.mkdir(parents=True, exist_ok=True)
    # Keep temporary resources, previous versions and build receipts outside the signed app.
    app = next((p for p in output.parents if p.suffix == '.app'), None)
    build_dir = Path(os.environ['TARGET_TEMP_DIR']) if app and os.environ.get('TARGET_TEMP_DIR') else (app.parent if app else output.parent)
    key = hashlib.sha256(os.fsencode(output)).hexdigest()[:12]
    cache = build_dir / ('.pocket-city-build-' + key)
    cache.mkdir(exist_ok=True)
    return output, cache


def sync_native_references(output, cache, preview):
    # Keep the native-only snapshot outside the directory served by WebKit.
    if output.parent.suffix != '.app':
        return
    native = output.parent / 'TaipeiPublicSourceSnapshot.json'
    source = os.environ.get('SAVVY_LOCAL_NATIVE_SOURCES') if preview else None
    if source:
        staged = cache / 'native-snapshot.next'
        shutil.copyfile(source, staged)
        os.replace(staged, native)
    else:
        native.unlink(missing_ok=True)
    # Local reviewed original links are native references, not public map feed data.
    references = output.parent / 'ReviewedOriginalLinks.json'
    reference_source = WEB.parent / 'DatePlanDemo/Main/ReviewedOriginalLinks.json'
    if preview and reference_source.is_file():
        shutil.copyfile(reference_source, cache / 'original-links.next')
        os.replace(cache / 'original-links.next', references)
    else:
        references.unlink(missing_ok=True)


def package(output):
    output, cache = resolve_output_and_cache(output)
    with (cache / 'package.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        preview = os.environ.get('CONFIGURATION') == 'Debug'
        build(output, cache, preview)
        sync_native_references(output, cache, preview)


def package_stub(output):
    output, cache = resolve_output_and_cache(output)
    with (cache / 'package.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        preview = os.environ.get('CONFIGURATION') == 'Debug'
        staging, previous, stamp = (cache / name for name in ('staging', 'previous', 'receipt.json'))
        for abandoned in (staging, previous):
            if abandoned.exists():
                shutil.rmtree(abandoned)
        stamp.unlink(missing_ok=True)
        staging.mkdir()
        try:
            (staging / 'stub.json').write_text(
                json.dumps({'packaged': False, 'flag': 'SAVVY_INCLUDE_POCKET_CITY'}, separators=(',', ':'))
            )
            if preview:
                creator_env = os.environ.get('SAVVY_LOCAL_CREATOR_SOURCES')
                creator = Path(creator_env) if creator_env else WEB.parent / 'CreatorLists/lala/CreatorPlaceSources.json'
                if creator.is_file():
                    shutil.copyfile(creator, staging / 'CreatorPlaceSources.json')
                catalog_js = WEB / 'place-photo-data.js'
                if catalog_js.is_file():
                    shutil.copyfile(catalog_js, staging / 'place-photo-data.js')
                    photos_dir = staging / 'assets/place-photos'
                    photos_dir.mkdir(parents=True, exist_ok=True)
                    for row in place_photo_catalog():
                        src = WEB / 'assets/place-photos' / row['file']
                        if src.is_file():
                            shutil.copyfile(src, photos_dir / row['file'])
            if output.exists():
                os.rename(output, previous)
            try:
                os.rename(staging, output)
            except BaseException:
                if previous.exists():
                    os.rename(previous, output)
                raise
        finally:
            if staging.exists():
                shutil.rmtree(staging)
        if previous.exists():
            shutil.rmtree(previous)
        sync_native_references(output, cache, preview)
        print('Pocket City 3D bundle skipped (set SAVVY_INCLUDE_POCKET_CITY=1 to include full assets).')


def build(output, cache, preview):
    staging, previous, stamp = (cache / name for name in ('staging', 'previous', 'receipt.json'))
    if previous.exists() and not output.exists():
        os.rename(previous, output)
    for abandoned in (staging, previous):
        if abandoned.exists():
            shutil.rmtree(abandoned)
    parts = prepare_data.verified_bundles()
    data_version = [digest(WEB / 'prepare_data.py'), parts]
    inputs = {name: WEB / name for name in runtime_paths()}
    if preview:
        creator = os.environ.get('SAVVY_LOCAL_CREATOR_SOURCES')
        inputs['CreatorPlaceSources.json'] = (Path(creator) if creator else
            WEB.parent / 'CreatorLists/lala/CreatorPlaceSources.json')
        if source := os.environ.get('SAVVY_LOCAL_POCKET_CITY_SOURCES'):
            inputs['savvy-place-sources.json'] = Path(source)
            conditions = os.environ.get('OTHER_SWIFT_FLAGS', '') + ' ' + os.environ.get('SWIFT_ACTIVE_COMPILATION_CONDITIONS', '')
            native = os.environ.get('SAVVY_LOCAL_NATIVE_SOURCES')
            flags = set(shlex.split(conditions))
            if native and not flags.intersection({'SAVVY_PUBLIC_DISCOVERY_BACKEND', '-DSAVVY_PUBLIC_DISCOVERY_BACKEND'}):
                references = local_reference_pins(json.loads(Path(native).read_text()), json.loads(Path(source).read_text()))
                reference_file = cache / 'local-reviewed-place-references.json'
                reference_file.write_text(json.dumps(references, ensure_ascii=False, separators=(',', ':')))
                inputs['local-reviewed-place-references.json'] = reference_file
        if tiles := os.environ.get('SAVVY_LOCAL_TAIPEI_TILES'):
            inputs.update(preview_tile_inputs(Path(tiles)))
    runtime = {name: digest(path) for name, path in inputs.items()}
    try:
        receipt = json.loads(stamp.read_text())
    except (FileNotFoundError, ValueError):
        receipt = {}

    actual = inventory(output)
    signature = {'runtime': runtime, 'bundles': data_version}
    if signature == receipt.get('inputs') and actual == receipt.get('files'):
        print(f'Pocket City up to date ({len(actual)} files).')
        return
    staging.mkdir()
    old_data = {n: v for n, v in receipt.get('files', {}).items() if n.startswith('data/')}
    current_data = {n: v for n, v in actual.items() if n.startswith('data/')}
    reuse_data = old_data and old_data == current_data and receipt.get('inputs', {}).get('bundles') == data_version
    try:
        if reuse_data:
            shutil.copytree(output / 'data', staging / 'data', copy_function=os.link)
        else:
            prepare_data.restore(staging / 'data', parts=parts)
        for name in STARTUP:
            if not (staging / 'data' / name).is_file():
                raise ValueError(f'Missing required Taipei asset: {name}')
        for name in runtime:
            dest = staging / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(inputs[name], dest)
            if digest(dest) != runtime[name]:
                raise ValueError(f'Asset changed during packaging: {name}')
        files = inventory(staging)
        new_stamp = cache / 'receipt.next'
        new_stamp.write_text(json.dumps({'inputs': signature, 'files': files}, separators=(',', ':')))
        if output.exists():
            os.rename(output, previous)
        try:
            os.rename(staging, output)
        except BaseException:
            if previous.exists():
                os.rename(previous, output)
            raise
        os.replace(new_stamp, stamp)
    finally:
        if staging.exists():
            shutil.rmtree(staging)
    if previous.exists():
        shutil.rmtree(previous)
    print(f'Packaged Pocket City ({len(files)} files, {sum(s[1] for s in files.values()):,} bytes).')


def regional_tile_names(manifest):
    for zoom, x, y in manifest['tiles']:
        if (not all(type(n) is int for n in (zoom, x, y)) or not 3 <= zoom <= 14
                or not 0 <= x < 2**zoom or not 0 <= y < 2**zoom):
            raise ValueError(f'Invalid regional tile: {zoom}/{x}/{y}')
        yield f'{zoom}-{x}-{y}.pbf'


def preview_tile_inputs(source):
    manifest = source / 'index.json'
    prefix = 'cities/map-tiles/taipei-preview/'
    names = ('index.json', *regional_tile_names(json.loads(manifest.read_text())))
    return {prefix + name: source / name for name in names}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    output = parser.parse_args(argv).output
    if include_pocket_city():
        package(output)
    else:
        package_stub(output)


if __name__ == '__main__':
    main()
