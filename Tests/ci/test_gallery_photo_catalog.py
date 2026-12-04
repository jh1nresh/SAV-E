import json
import re
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PHOTOS_DIR = ROOT / 'SAV-E/Resources/BundledVenuePhotos'
SAFE_PHOTO_FILE = re.compile(r'^[A-Za-z0-9_-]+\.jpg$')


def load_place_photo_catalog(photos_dir: Path = PHOTOS_DIR):
    module = (photos_dir / 'place-photo-data.js').read_text(encoding='utf-8').strip()
    if not module.startswith('export default ') or not module.endswith(';'):
        raise ValueError('place-photo-data.js must be an export default JSON array')
    rows = json.loads(module[len('export default '):-1])
    if not isinstance(rows, list) or not rows:
        raise ValueError('place-photo-data.js must contain a non-empty list')
    seen_ids = set()
    for row in rows:
        row_id = row.get('id', '')
        if not isinstance(row_id, str) or not row_id or row_id in seen_ids:
            raise ValueError(f'duplicate or empty id: {row_id!r}')
        seen_ids.add(row_id)
        filename = row.get('file', '')
        if not isinstance(filename, str) or not SAFE_PHOTO_FILE.match(filename):
            raise ValueError(f'unsafe photo filename: {filename!r}')
        if not isinstance(row.get('credit'), str) or not row['credit'].strip():
            raise ValueError(f'missing credit for {row_id}')
        if not isinstance(row.get('commonsFile'), str) or not row['commonsFile'].strip():
            raise ValueError(f'missing commonsFile for {row_id}')
        width = row.get('width', 0)
        height = row.get('height', 0)
        if not isinstance(width, int) or not isinstance(height, int) or width <= 0 or height <= 0:
            raise ValueError(f'invalid dimensions for {row_id}')
    return rows


class PhotoCatalogTests(unittest.TestCase):
    def test_every_reviewed_photo_exists_with_credit_and_dimensions(self):
        rows = load_place_photo_catalog()
        self.assertEqual(len(rows), 9)
        for row in rows:
            photo = PHOTOS_DIR / row['file']
            self.assertTrue(photo.is_file(), row['file'])
            self.assertEqual(photo.read_bytes()[:2], b'\xff\xd8')
            self.assertEqual(len(row['point']), 2)
            self.assertTrue(119 < row['point'][0] < 123)
            self.assertTrue(24 < row['point'][1] < 26)

    def test_same_name_branches_keep_separate_ids_files_and_addresses(self):
        rows = load_place_photo_catalog()
        branches = [row for row in rows if row['name'].startswith('美觀園')]
        self.assertEqual(len(branches), 2)
        for key in ('id', 'file', 'streetAddress'):
            self.assertEqual(len({row[key] for row in branches}), 2)

    def invalid(self, mutate):
        rows = load_place_photo_catalog()
        mutate(rows)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / 'place-photo-data.js').write_text('export default ' + json.dumps(rows) + ';', encoding='utf-8')
            with self.assertRaises(ValueError):
                load_place_photo_catalog(root)

    def test_path_escape_rejected(self):
        self.invalid(lambda rows: rows[0].update(file='../other.jpg'))

    def test_duplicate_identity_rejected(self):
        self.invalid(lambda rows: rows.append(rows[0]))

    def test_unattributed_photo_rejected(self):
        self.invalid(lambda rows: rows[0].update(credit=''))

    def test_invalid_dimensions_rejected(self):
        self.invalid(lambda rows: rows[0].update(width=0))


if __name__ == '__main__':
    unittest.main()
