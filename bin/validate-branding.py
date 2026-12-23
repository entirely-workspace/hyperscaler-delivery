#!/usr/bin/env python3
"""Check a partner's branding before the kit stores it as a branding package (#2629, decision 0039).

    validate-branding.py <repository> [--files-json <out>]

The branding is classic's censhare-Custom custom/ folder, found beside the source customization.json names
(<dirname of source>/custom), or, in a repository without customization.json, beside a root branding.json manifest
{"vendor": "<vendor>", "package": "<package>"} (who delivers it, as customization.json says; "branding": "<name>.json"
optional). The cell's intake runs it too, on the files the store sent, with such a branding.json. The package is exactly these files under it, and nothing else may be there:

    <name>.json                              the web client branding: release.brandings with one branding besides
                                             censhare5, its 8 colours (color20-23 and their _dark) as #rgb or #rrggbb
    assets/images/logo_<branding>.png        its logos, PNG
    assets/images/logo_<branding>_dark.png
    login/                                   optional, the login page (docs/LOGIN-THEME.md): background, logo,
                                             form-background, header-logo, footer-logo (each also _dark) as png, jpg,
                                             jpeg or svg; favicon.ico, favicon.svg; login.json

A file under custom/ that is not one of them is refused with its path, never left out: what the partner sees in their
repository is what the cell gets. Images are checked by their bytes (no script named .svg), against Cognito's limits
(750 KB per image, about 1.4 MB in all, a form logo 1:1 to 4:1); login.json by the keys and values
scripts/lib/login-style.py applies; every file by the package credential scan (scripts/validate-customization.py).
Symbolic links are refused, and the branding root must be inside the repository.

In a git work tree the files are the tracked ones (what a checkout delivers); otherwise every file on disk.
--files-json writes the sorted paths (relative to the repository) the store holds, only when the branding passes.

Exit: 0 passes (warnings are printed), 1 refused (one `error: <path>: <why>` line per problem), 2 could not check.
Runs with python3 -I and the standard library only: it reads the partner's files and imports nothing beside it.
"""
import json, os, re, struct, subprocess, sys
import xml.etree.ElementTree as ET

COLOURS = ('color20', 'color21', 'color22', 'color23', 'color20_dark', 'color21_dark', 'color22_dark', 'color23_dark')
COLOUR = re.compile(r'^#([0-9A-Fa-f]{3}){1,2}$')
PNG = b'\x89PNG\r\n\x1a\n'
# scripts/lib/login-style.py: Cognito's per-image limit, the assets of one update request, the image names it reads.
MAX_ASSET = 750_000
MAX_ASSETS = 1_400_000
# Any branding file (a web logo, the branding .json) and how many (#2658 review): checked from the sizes, before a read.
# The cell's intake refuses more than INTAKE_BYTES in all from its listing, before it downloads anything.
MAX_FILE = 2_000_000
MAX_FILES = 32
IMAGE_EXT = ('png', 'jpg', 'jpeg', 'svg')
IMAGES = {s + d for s in ('logo', 'background', 'form-background', 'header-logo', 'footer-logo') for d in ('', '_dark')}
LAYOUT = {'mode', 'form', 'spacing', 'color20', 'color21', 'color20_dark', 'color21_dark'}
# An SVG is an image here, never a document that runs something when Cognito's page shows it.
SVG_ACTIVE = re.compile(rb'(?i)<script|<foreignObject|javascript:|<!ENTITY|<!DOCTYPE|\son[a-z]+\s*=')

# The package credential scan of scripts/validate-customization.py (credential_hits), kept identical.
PRIVATE_KEY = re.compile(rb'-----BEGIN (?:RSA |EC |DSA |OPENSSH |ENCRYPTED )?PRIVATE KEY-----')
AWS_KEY_ID = re.compile(rb'\b(?:AKIA|ASIA)[0-9A-Z]{16}\b')
PASSWORD = re.compile(rb'(?i)\b(?:pass(?:word|wd)?|secret)"?\s*[=:]\s*"([^"\n]{4,})"'
                      rb'|<(?:pass(?:word|wd)?|secret)>([^<\n]{4,})</')
PLACEHOLDER = re.compile(rb'(?i)^(?:redacted|todo|changeme|change_me|change-me|secret|password|x+|\*+'
                         rb'|<[^>]*>|.*[{}$].*)$')


def credential_hits(data):
    hits = []
    if PRIVATE_KEY.search(data):
        hits.append('a private key')
    if AWS_KEY_ID.search(data):
        hits.append('an AWS access key id')
    if any(not PLACEHOLDER.match((m.group(1) or m.group(2)).strip()) for m in PASSWORD.finditer(data)):
        hits.append('a password-like value')
    return hits


class Report:
    def __init__(self): self.errors, self.warnings = [], []
    def error(self, path, why): self.errors.append(f'{path}: {why}')
    def warn(self, path, why): self.warnings.append(f'{path}: {why}')


class NoCheck(Exception):
    pass


def inside(repo, rel):
    """rel is a relative path that stays in the repository: no absolute path, no .., no link on the way."""
    if not rel or os.path.isabs(rel) or '\\' in rel or any(p == '..' for p in rel.split('/')):
        return False
    path = repo
    for part in [p for p in rel.split('/') if p not in ('', '.')]:
        path = os.path.join(path, part)
        if os.path.islink(path):
            return False
    return True


def branding_root(repo, r):
    """(custom folder relative to the repository, the branding file it names or None), or None when refused."""
    spec_path, manifest_path = os.path.join(repo, 'customization.json'), os.path.join(repo, 'branding.json')
    if os.path.isfile(spec_path):
        try:
            spec = json.load(open(spec_path, encoding='utf-8-sig'))
        except Exception as e:
            r.error('customization.json', f'is not JSON: {e}')
            return None
        source = spec.get('source') if isinstance(spec, dict) else None
        if not isinstance(source, str) or not source.strip('/'):
            r.error('customization.json', 'has no source: the branding is the custom/ folder beside it')
            return None
        source = source.strip('/')
        if not inside(repo, source):
            r.error('customization.json', f'source {source} is not a folder inside the repository')
            return None
        client = spec.get('client')
        name = client.get('branding') if isinstance(client, dict) else None
        root = os.path.dirname(source)
    elif os.path.isfile(manifest_path):
        try:
            manifest = json.load(open(manifest_path, encoding='utf-8-sig'))
        except Exception as e:
            r.error('branding.json', f'is not JSON: {e}')
            return None
        if not isinstance(manifest, dict) or not {'vendor', 'package'} <= set(manifest) <= {'vendor', 'package', 'branding'} \
                or not all(isinstance(manifest[k], str) and re.match(r'^[a-z0-9][a-z0-9_-]*$', manifest[k])
                           for k in ('vendor', 'package')):
            r.error('branding.json', 'must be {"vendor": "<vendor>", "package": "<package>"}: who delivers it (and '
                                     'optionally "branding": "<name>.json", the branding file in custom/)')
            return None
        name, root = manifest.get('branding'), ''
    else:
        r.error('.', 'no branding to deliver: neither customization.json nor branding.json')
        return None
    if name is not None and not (isinstance(name, str) and re.match(r'^[^/\\.][^/\\]*\.json$', name)):
        r.error('branding.json' if not root and not os.path.isfile(spec_path) else 'customization.json',
                'the branding must be named as a .json file in custom/')
        return None
    custom = f'{root}/custom' if root else 'custom'
    if not inside(repo, custom):
        r.error(custom, 'is a symbolic link or outside the repository')
        return None
    if not os.path.isdir(os.path.join(repo, custom)):
        r.error(custom, 'no branding to deliver: there is no custom/ folder')
        return None
    return custom, name


def listed(repo, custom):
    """The files under custom/, relative to custom/: git's tracked files in a work tree, else what is on disk. A link
    (to a file or a folder) is listed too, to be refused."""
    try:
        inside_tree = subprocess.run(['git', '-C', repo, 'rev-parse', '--is-inside-work-tree'], capture_output=True, text=True)
        if inside_tree.returncode == 0 and inside_tree.stdout.strip() == 'true':
            out = subprocess.run(['git', '-C', repo, 'ls-files', '-z', '--', custom], capture_output=True, check=True)
            return sorted(p[len(custom) + 1:] for p in out.stdout.decode('utf-8', 'surrogateescape').split('\0') if p)
    except (OSError, subprocess.CalledProcessError):
        pass
    found = []
    base = os.path.join(repo, custom)
    for d, dirs, files in os.walk(base):
        rel = os.path.relpath(d, base)
        for f in files + [x for x in dirs if os.path.islink(os.path.join(d, x))]:
            found.append(f if rel == '.' else f'{rel}/{f}'.replace(os.sep, '/'))
    return sorted(found)


def brandings(data):
    rel = data.get('release') if isinstance(data, dict) else None
    items = rel.get('brandings') if isinstance(rel, dict) else None
    if not isinstance(items, list):
        return None
    return [b for b in items if isinstance(b, dict) and b.get('name') != 'censhare5']


def image_size(path, data):
    """(width, height) of a PNG, JPEG or SVG; (0, 0) for an SVG without a usable size or an ICO. Raises ValueError with
    the reason when the bytes are not what the name says."""
    ext = os.path.splitext(path)[1][1:].lower()
    if ext == 'png':
        if data[:8] != PNG or len(data) < 24:
            raise ValueError('is not a PNG')
        return struct.unpack('>II', data[16:24])
    if ext in ('jpg', 'jpeg'):
        if data[:3] != b'\xff\xd8\xff':
            raise ValueError('is not a JPEG')
        i = 2
        while i + 9 <= len(data):
            if data[i] != 0xFF:
                i += 1
            elif data[i + 1] in (0xFF, 0x01) or 0xD0 <= data[i + 1] <= 0xD8:
                i += 1 if data[i + 1] == 0xFF else 2
            elif 0xC0 <= data[i + 1] <= 0xCF and data[i + 1] not in (0xC4, 0xC8, 0xCC):
                h, w = struct.unpack('>HH', data[i + 5:i + 9])
                if w and h:
                    return w, h
                break
            else:
                i += 2 + struct.unpack('>H', data[i + 2:i + 4])[0]
        raise ValueError('is not a JPEG with a size')
    if ext == 'svg':
        head = data.lstrip(b'\xef\xbb\xbf \t\r\n')
        if not (head.startswith(b'<svg') or head.startswith(b'<?xml')):
            raise ValueError('is not an SVG')
        if SVG_ACTIVE.search(data):
            raise ValueError('is an SVG with a script, a DOCTYPE, an entity or an event handler: only a plain image')
        # Only the XML declaration: ElementTree drops processing instructions, and an <?xml-stylesheet?> loads a style.
        # The name must end there: <?xml-stylesheet?> can also be the file's first bytes (#2677 review).
        if b'<?' in (head[5:] if re.match(rb'<\?xml\s', head) else head):
            raise ValueError('is an SVG with a processing instruction (an <?xml-stylesheet?> loads a style): only a plain image')
        try:
            root = ET.fromstring(data)
        except ET.ParseError as e:
            raise ValueError(f'is not an SVG: {e}')
        if root.tag.rsplit('}', 1)[-1] != 'svg':
            raise ValueError('is not an SVG')
        why = svg_active(root)
        if why:
            raise ValueError(f'is an SVG with {why}: only a plain image')
        box = (root.get('viewBox') or '').replace(',', ' ').split()
        try:
            return (float(box[2]), float(box[3])) if len(box) == 4 else \
                (float(root.get('width', '').removesuffix('px')), float(root.get('height', '').removesuffix('px')))
        except ValueError:
            return 0, 0
    if ext == 'ico':
        if data[:4] != b'\0\0\1\0':
            raise ValueError('is not an ICO')
        return 0, 0
    raise ValueError('is not an image the login page takes')


SVG_NS = 'http://www.w3.org/2000/svg'
XLINK_NS = 'http://www.w3.org/1999/xlink'
# The elements a logo is drawn with (#2658 review): shapes, text, paint servers, clipping, masks, filters, inline images.
# Nothing that animates, links out, embeds a document or runs something.
SVG_ELEMENTS = {
    'svg', 'g', 'defs', 'symbol', 'use', 'title', 'desc', 'metadata', 'style', 'switch',
    'path', 'rect', 'circle', 'ellipse', 'line', 'polyline', 'polygon', 'text', 'tspan', 'textpath', 'image', 'marker',
    'lineargradient', 'radialgradient', 'stop', 'pattern', 'clippath', 'mask', 'filter',
    'feblend', 'fecolormatrix', 'fecomponenttransfer', 'fefunca', 'fefuncb', 'fefuncg', 'fefuncr', 'fecomposite',
    'feconvolvematrix', 'fediffuselighting', 'fedisplacementmap', 'fedistantlight', 'fedropshadow', 'feflood',
    'fegaussianblur', 'femerge', 'femergenode', 'femorphology', 'feoffset', 'fepointlight', 'fespecularlighting',
    'fespotlight', 'fetile', 'feturbulence'}
# Editors' own namespaces, which a browser ignores: kept only inside <metadata> or as attributes.
EDITOR_NS = ('http://www.inkscape.org/', 'http://sodipodi.sourceforge.net/', 'http://www.w3.org/1999/02/22-rdf-syntax-ns',
             'http://creativecommons.org/', 'http://purl.org/dc/', 'http://ns.adobe.com/', 'http://www.bohemiancoding.com/',
             'http://www.figma.com/')
# CSS that loads or runs something, in a <style> or a style attribute: any escape (\69mport, \75 rl(), so the rest
# cannot be hidden), @import, a url() that is not #local, image-set(), expression(), javascript:.
CSS_OUT = re.compile(r'(?i)\\|@import|url\(\s*(?![\'"]?\s*#)|image-set\(|expression\(|javascript:')
# A url() in any attribute (fill, filter, clip-path, mask, marker-*) must stay inside the image.
URL_OUT = re.compile(r'(?i)url\(\s*(?![\'"]?\s*#)|javascript:')


def ns_local(name):
    """(namespace, local name in lower case) of an element or attribute name as ElementTree gives it."""
    if name.startswith('{'):
        ns, _, n = name[1:].partition('}')
        return ns, n.lower()
    return '', name.lower()


def svg_active(root):
    """What in a parsed SVG could run or load something when a page shows it, or None (#2629, #2658 reviews): the tree
    as parsed, so a namespace prefix or an encoded value changes nothing. Only the elements of SVG_ELEMENTS; links stay
    inside the image (#id) or are inline images; no url() leaves it, in any attribute or style."""
    def walk(el, in_metadata):
        if not isinstance(el.tag, str):
            return None
        ns, tag = ns_local(el.tag)
        if in_metadata:
            if ns in ('', SVG_NS, 'http://www.w3.org/1999/xhtml'):
                return f'a {tag} element inside metadata'
        elif ns not in ('', SVG_NS) and not ns.startswith(EDITOR_NS):
            return f'an element of another namespace ({tag})'
        elif ns in ('', SVG_NS) and tag not in SVG_ELEMENTS:
            return f'a {tag} element'
        if tag == 'style' and ns in ('', SVG_NS) and CSS_OUT.search(el.text or ''):
            return 'a style that loads or runs something'
        for name, value in el.attrib.items():
            ans, a = ns_local(name)
            v = value.strip()
            if a.startswith('on'):
                return f'an event handler ({a})'
            if a == 'base' and ans == 'http://www.w3.org/XML/1998/namespace':
                return 'an xml:base'
            if a == 'href' and ans in ('', XLINK_NS) and not (
                    v.startswith('#') or re.match(r'(?i)^data:image/(png|jpeg|gif);base64,', v)):
                return f'a link out of the image ({v[:60]})'
            if a == 'style' and CSS_OUT.search(v):
                return 'a style that loads or runs something'
            if URL_OUT.search(v):
                return f'a url() out of the image ({a})'
        for child in el:
            why = walk(child, in_metadata or (tag == 'metadata' and ns in ('', SVG_NS)))
            if why:
                return why
        return None
    return walk(root, False)


def check_login_json(path, data, r):
    try:
        login = json.loads(data.decode('utf-8-sig'))
    except Exception as e:
        r.error(path, f'is not JSON: {e}')
        return {}
    if not isinstance(login, dict):
        r.error(path, 'must be an object')
        return {}
    extra = sorted(set(login) - LAYOUT)
    if extra:
        r.error(path, f'has {", ".join(extra)}: only {", ".join(sorted(LAYOUT))}')
    if login.get('mode', 'light') not in ('light', 'dark', 'auto'):
        r.error(path, 'mode must be light, dark or auto')
    form = login.get('form', {})
    if not isinstance(form, dict) or set(form) - {'horizontal', 'vertical', 'cornerRadius'}:
        r.error(path, 'form takes horizontal, vertical and cornerRadius only')
    else:
        if form.get('horizontal', 'left') not in ('left', 'center', 'right'):
            r.error(path, 'form.horizontal must be left, center or right')
        if form.get('vertical', 'top') not in ('top', 'center', 'bottom'):
            r.error(path, 'form.vertical must be top, center or bottom')
        radius = form.get('cornerRadius', 0)
        if isinstance(radius, bool) or not isinstance(radius, (int, float)) or not 0 <= radius <= 20:
            r.error(path, 'form.cornerRadius must be a number from 0 to 20')
    if login.get('spacing', 'regular') not in ('compact', 'regular'):
        r.error(path, 'spacing must be compact or regular')
    for k in ('color20', 'color21', 'color20_dark', 'color21_dark'):
        if k in login and not (isinstance(login[k], str) and COLOUR.match(login[k])):
            r.error(path, f'{k} is not a #rgb or #rrggbb colour')
    for a, b in (('color20', 'color21'), ('color20_dark', 'color21_dark')):
        if (a in login) != (b in login):
            r.error(path, f'{a} and {b} go together: give both, or neither')
    return login


def check(repo, r):
    """The repository-relative paths of the branding's files when it passes (errors in r otherwise)."""
    found = branding_root(repo, r)
    if found is None:
        return None
    custom, named = found
    files = listed(repo, custom)
    if not files:
        r.error(custom, 'no branding to deliver: custom/ is empty')
        return None
    for f in files:
        if os.path.islink(os.path.join(repo, custom, f)):
            r.error(f'{custom}/{f}', 'is a symbolic link: the branding holds files only')
    files = [f for f in files if not os.path.islink(os.path.join(repo, custom, f))]
    if len(files) > MAX_FILES:
        r.error(custom, f'holds {len(files)} files: a branding has at most {MAX_FILES}')
        return None
    big = [(f, os.path.getsize(os.path.join(repo, custom, f))) for f in files]
    big = [(f, n) for f, n in big if n > MAX_FILE]
    for f, n in big:
        r.error(f'{custom}/{f}', f'is {n // 1000} KB; a branding file is at most {MAX_FILE // 1000} KB')
    if big:
        return None

    # The web client branding: one .json at the top of custom/, named or the only one.
    jsons = [f for f in files if '/' not in f and f.endswith('.json')]
    if named is not None:
        if named not in jsons:
            r.error(f'{custom}/{named}', 'the branding file named is not in custom/')
            return None
        bfile = named
    elif len(jsons) > 1:
        r.error(custom, f'holds several branding files ({" ".join(f"{custom}/{j}" for j in jsons)}): '
                        'a cell has one look, keep one')
        return None
    elif not jsons:
        r.error(custom, 'no branding to deliver: no <name>.json web client branding in custom/')
        return None
    else:
        bfile = jsons[0]
    bpath = f'{custom}/{bfile}'
    try:
        data = json.load(open(os.path.join(repo, bpath), encoding='utf-8-sig'))
    except Exception as e:
        r.error(bpath, f'is not JSON: {e}')
        return None
    own = brandings(data)
    if own is None:
        r.error(bpath, 'has no release.brandings')
        return None
    if len(own) != 1:
        r.error(bpath, f'needs exactly one branding besides censhare5 (one cell, one look), found {len(own)}')
        return None
    b = own[0]
    name = b.get('name')
    if not (isinstance(name, str) and re.match(r'^[A-Za-z0-9]+$', name)) or name == 'client':
        r.error(bpath, 'the branding name must be letters and digits only, and not client')
        return None
    bad = [k for k in COLOURS if not (isinstance(b.get(k), str) and COLOUR.match(b[k]))]
    if bad:
        r.error(bpath, f'branding {name}: not a #rgb or #rrggbb colour: {" ".join(bad)}')
    logos = (f'assets/images/logo_{name}.png', f'assets/images/logo_{name}_dark.png')

    allowed, login = set(), {}
    stems = {}
    for f in files:
        path = f'{custom}/{f}'
        if f == bfile or f in logos:
            allowed.add(f)
            continue
        if f.startswith('login/') and f.count('/') == 1:
            base = f.split('/', 1)[1]
            stem, ext = os.path.splitext(base.lower())
            ext = ext[1:]
            if (stem in IMAGES and ext in IMAGE_EXT) or (stem == 'favicon' and ext in ('ico', 'svg')) \
                    or (stem, ext) == ('login', 'json'):
                key = (stem, ext) if stem == 'favicon' else stem
                if key in stems:
                    r.error(path, f'and {custom}/{stems[key]} are one login image: keep one')
                    continue
                stems[key] = f
                allowed.add(f)
                continue
        if f in jsons:
            r.error(path, f'is a second branding file besides {bpath}: a cell has one look, keep one')
        else:
            r.error(path, 'is not a branding file (custom/ holds <name>.json, assets/images/logo_<branding>[_dark].png '
                          'and login/ images and login.json only)')
    for logo in logos:
        data = open(os.path.join(repo, custom, logo), 'rb').read() if logo in files else b''
        if data[:8] != PNG:
            r.error(f'{custom}/{logo}', f'branding {name}: missing or not a PNG')

    if 'login' in stems:
        login = check_login_json(f'{custom}/{stems["login"]}',
                                 open(os.path.join(repo, custom, stems['login']), 'rb').read(), r)
    mode = login.get('mode', 'light') if isinstance(login.get('mode'), str) else 'light'

    # Cognito: each image at most 750 KB, a form logo 1:1 to 4:1, and what one update sends at most about 1.4 MB.
    def b64(n): return 4 * ((n + 2) // 3)
    total = 0
    for key, f in sorted(stems.items(), key=lambda x: x[1]):
        if key == 'login':
            continue
        path, full = f'{custom}/{f}', os.path.join(repo, custom, f)
        if os.path.getsize(full) > MAX_ASSET:
            r.error(path, f'is {os.path.getsize(full) // 1000} KB; Cognito takes at most {MAX_ASSET // 1000} KB per image')
            continue
        data = open(full, 'rb').read()
        try:
            w, h = image_size(f, data)
        except ValueError as e:
            r.error(path, str(e))
            continue
        stem = key if isinstance(key, str) else key[0]
        if stem in ('logo', 'logo_dark') and w and h and not 1.0 <= w / h <= 4.0:
            r.error(path, f'logo ratio {w / h:.2f}:1 is outside Cognito\'s 1:1-4:1')
        dark = stem.endswith('_dark')
        if dark and mode == 'light':
            if stem[:-5] not in stems:
                r.warn(path, 'is not used: a _dark image needs "mode" dark or auto in login.json')
            continue
        total += b64(len(data))
    if 'logo' not in stems and 'logo_dark' not in stems:
        # Without a login logo the web client's logo is the form logo; the web client takes any logo, Cognito's form
        # logo does not, so the login page then keeps the Entirely logo (scripts/lib/login-style.py): a warning.
        web = os.path.join(repo, custom, logos[0])
        data = open(web, 'rb').read() if os.path.isfile(web) else b''
        if data[:8] == PNG and len(data) >= 24:
            w, h = struct.unpack('>II', data[16:24])
            if h and not 1.0 <= w / h <= 4.0:
                r.warn(f'{custom}/{logos[0]}', f'logo ratio {w / h:.2f}:1 is outside Cognito\'s 1:1-4:1: the login '
                                               'page shows the Entirely logo (add login/logo.png for it)')
            total += b64(len(data))
    if total > MAX_ASSETS:
        r.error(f'{custom}/login', f'the login images together are {total // 1000} KB (base64); one Cognito update '
                                   f'takes about {MAX_ASSETS // 1000} KB: make them smaller')

    for f in sorted(allowed):
        hits = credential_hits(open(os.path.join(repo, custom, f), 'rb').read())
        for what in ('a private key', 'an AWS access key id'):
            if what in hits:
                r.error(f'{custom}/{f}', f'contains {what}')
        if 'a password-like value' in hits:
            r.warn(f'{custom}/{f}', 'may contain a password (check it is not a real credential)')
    return name, sorted(f'{custom}/{f}' for f in allowed)


def main(argv):
    args, out = [], None
    i = 0
    while i < len(argv):
        if argv[i] == '--files-json' and i + 1 < len(argv):
            out, i = argv[i + 1], i + 2
        elif argv[i] in ('-h', '--help'):
            print(__doc__)
            return 0
        else:
            args.append(argv[i])
            i += 1
    if len(args) != 1:
        print('usage: validate-branding.py <repository> [--files-json <out>]', file=sys.stderr)
        return 2
    repo = args[0]
    if not os.path.isdir(repo):
        print(f'error: {repo} is not a folder', file=sys.stderr)
        return 2
    r = Report()
    try:
        result = check(repo, r)
    except OSError as e:
        print(f'error: could not read the branding: {e}', file=sys.stderr)
        return 2
    for w in r.warnings:
        print(f'warning: {w}')
    for e in r.errors:
        print(f'error: {e}')
    if r.errors or result is None:
        print(f'{repo}: branding refused ({len(r.errors)} problem(s))')
        return 1
    name, files = result
    if out:
        with open(out, 'w') as fh:
            json.dump(files, fh)
    print(f'{repo}: branding {name} ok - {len(files)} files')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
