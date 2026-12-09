"""Puts an outfit from one 부기 picture onto another pose of 부기.

The outfit is cut from outfit_N.png by comparing it with base.png, then
moved onto the pose by the pose's body; hats are placed by the beak.
"""
import sys, functools, numpy as np
from PIL import Image
from scipy import ndimage

import os
SRC = os.path.join(os.path.dirname(__file__), '..', 'assets', 'boogi') + '/'

def load(n):
    return np.array(Image.open(SRC + n + '.png').convert('RGBA')).astype(np.float32)

def body_region(img, share=.15):
    """The white bean of 부기: the largest light, low-saturation region."""
    rgb, a = img[..., :3], img[..., 3]
    mx, mn = rgb.max(2), rgb.min(2)
    light = (a > 200) & (mn > 150) & (mx - mn < 30)
    lab, n = ndimage.label(light)
    sizes = ndimage.sum(light, lab, range(1, n + 1))
    big = sizes.max()
    keep = [i + 1 for i, s in enumerate(sizes) if s > share * big]
    body = np.isin(lab, keep)
    return ndimage.binary_fill_holes(body)

def frame(mask):
    ys, xs = np.nonzero(mask)
    cy, cx = ys.mean(), xs.mean()
    cov = np.cov(np.vstack([xs - cx, ys - cy]))
    w, v = np.linalg.eigh(cov)
    axis = v[:, np.argmax(w)]
    if axis[1] < 0: axis = -axis
    angle = np.degrees(np.arctan2(axis[0], axis[1]))  # lean from vertical
    proj = (xs - cx) * axis[0] + (ys - cy) * axis[1]
    return dict(cx=cx, cy=cy, angle=angle, h=proj.max() - proj.min(),
                top=ys.min(), bottom=ys.max())

def shoes(img):
    rgb, a = img[..., :3], img[..., 3]
    dark = (a > 200) & (rgb.max(2) < 70)
    H = img.shape[0]
    band = dark.copy(); band[: int(H * .86)] = False
    ys, xs = np.nonzero(band)
    return xs.min(), xs.max(), ys.max()

def warp(layer, scale, angle, src_c, dst_c, out_shape, stretch=1.0):
    """Similarity transform of an RGBA layer: scale and rotate about src_c,
    then move src_c to dst_c."""
    th = np.radians(angle)
    c, s = np.cos(th), np.sin(th)
    # output (y, x) -> input
    H, W = out_shape
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    dy, dx = yy - dst_c[0], xx - dst_c[1]
    # inverse rotate then inverse scale
    ix = (c * dx + s * dy) / (scale * stretch) + src_c[1]
    iy = (-s * dx + c * dy) / scale + src_c[0]
    out = np.zeros((H, W, 4), np.float32)
    for k in range(4):
        out[..., k] = ndimage.map_coordinates(layer[..., k], [iy, ix], order=1, cval=0)
    return out

@functools.lru_cache(None)
def clothes_of(outfit_name):
    base, out = load('base'), load(outfit_name)
    bx0, bx1, by = shoes(base)
    ox0, ox1, oy = shoes(out)
    scale0 = (ox1 - ox0) / (bx1 - bx0)
    cb = ((bx0 + bx1) / 2, by); co0 = ((ox0 + ox1) / 2, oy)
    # refine on the head, which outfits rarely change, so clothes come out
    # without ghost eyes and beaks
    H = out.shape[0]
    def cost(scale, dx, dy):
        b = warp(base, scale, 0, (cb[1], cb[0]), (co0[1] + dy, co0[0] + dx), out.shape[:2])
        band = slice(int(H * .08), int(H * .4))
        both = (b[band, :, 3] > 200) & (out[band, :, 3] > 200)
        return np.abs(b[band, :, :3] - out[band, :, :3]).max(2)[both].mean()
    best = (cost(scale0, 0, 0), scale0, 0, 0)
    for scale in np.linspace(scale0 * .96, scale0 * 1.04, 9):
        for dx in range(-6, 7, 2):
            for dy in range(-10, 11, 2):
                c = cost(scale, dx, dy)
                if c < best[0]: best = (c, scale, dx, dy)
    _, scale, dx, dy = best
    for d2x in (-1, 0, 1):
        for d2y in (-1, 0, 1):
            c = cost(scale, dx + d2x, dy + d2y)
            if c < best[0]: best = (c, scale, dx + d2x, dy + d2y)
    _, scale, dx, dy = best
    co = (co0[0] + dx, co0[1] + dy)
    based = warp(base, scale, 0, (cb[1], cb[0]), (co[1], co[0]), out.shape[:2])
    diff = np.abs(out[..., :3] - based[..., :3]).max(2)
    mask = (out[..., 3] > 128) & ((diff > 60) | (based[..., 3] < 60))
    mask = ndimage.binary_opening(mask, iterations=2)
    lab, n = ndimage.label(mask)
    sizes = ndimage.sum(mask, lab, range(1, n + 1))
    keep = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > 400])
    keep = ndimage.binary_closing(keep, iterations=2) & (out[..., 3] > 128)
    fb = frame(body_region(based))
    face_line = fb['top'] + .40 * fb['h']
    lab, n = ndimage.label(keep)
    final = np.zeros_like(keep)
    for i in range(1, n + 1):
        part = lab == i
        ys, xs = np.nonzero(part)
        final |= part & (np.arange(part.shape[0])[:, None] > face_line)
    layer = out.copy(); layer[..., 3] = np.where(final, out[..., 3], 0)
    # headwear: everything the outfit adds on the head, with what it covers
    rows = np.arange(out.shape[0])[:, None]
    hw = keep & (rows <= face_line)
    hw = ndimage.binary_fill_holes(ndimage.binary_dilation(hw, iterations=5))
    hw &= out[..., 3] > 20
    lab, n = ndimage.label(hw)
    sizes = ndimage.sum(hw, lab, range(1, n + 1))
    hw = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > 600])
    hat = bool(hw.any()) and np.nonzero(hw)[0].min() < fb['top'] - 8
    head = out.copy(); head[..., 3] = np.where(hw, out[..., 3], 0)
    return layer, fb, based, dict(head=head, hat=hat, any=bool(hw.any()))

def beak(img, fr):
    rgb, a = img[..., :3], img[..., 3]
    m = (a > 200) & (rgb[..., 0] > 200) & (rgb[..., 1] > 160) & (rgb[..., 2] < 90)
    m &= np.arange(img.shape[0])[:, None] < fr['top'] + .45 * fr['h']
    # the beak sits inside the white bean; pompoms and stars do not
    inside = ndimage.binary_fill_holes(ndimage.binary_dilation(body_region(img), iterations=3))
    lab, n = ndimage.label(m)
    score = ndimage.sum(inside, lab, range(1, n + 1))
    ys, xs = np.nonzero(lab == np.argmax(score) + 1)
    return ys.mean(), xs.mean()

PAD_TOP, PAD_SIDE = .2, .1

def held(pose):
    """What 부기 holds in front of its body: the big heart and the wings
    hugging it in the love pose. The clothes go behind these, so they stay
    exactly as in the original picture. Empty for poses without them."""
    rgb, a = pose[..., :3], pose[..., 3]
    red = (a > 200) & (rgb[..., 0] > 190) & (rgb[..., 1] < 110) & (rgb[..., 2] < 110)
    lab, n = ndimage.label(red)
    if n == 0:
        return np.zeros(a.shape, bool)
    sizes = ndimage.sum(red, lab, range(1, n + 1))
    # the heart is held across the body: its middle is inside the body's box
    bys, bxs = np.nonzero(body_region(pose))
    def across(i):
        ys, xs = np.nonzero(lab == i)
        return (bxs.min() < xs.mean() < bxs.max()) and (bys.min() < ys.mean() < bys.max())
    big = [i + 1 for i, s in enumerate(sizes) if s > 5000 and across(i + 1)]
    if not big:
        return np.zeros(a.shape, bool)
    heart = np.isin(lab, big)
    mx, mn = rgb.max(2), rgb.min(2)
    light = (a > 200) & (mn > 150) & (mx - mn < 30)
    llab, ln = ndimage.label(light)
    lsizes = ndimage.sum(light, llab, range(1, ln + 1))
    near = ndimage.binary_dilation(heart, iterations=25)
    wings = [i + 1 for i, s in enumerate(lsizes)
             if 1000 < s < .4 * lsizes.max() and near[llab == i + 1].any()]
    front = heart | np.isin(llab, wings)
    # a wing whose white runs into the belly is not its own region: the two
    # wings hug the heart symmetrically, so mirror the found wing across the
    # heart's middle and keep the white it lands on
    if wings:
        ys, xs = np.nonzero(heart)
        mid = xs.min() + xs.max()
        wy, wx = np.nonzero(np.isin(llab, wings))
        mirror = np.zeros_like(front)
        mx_ = mid - wx
        ok = (mx_ >= 0) & (mx_ < front.shape[1])
        mirror[wy[ok], mx_[ok]] = True
        mirror = ndimage.binary_dilation(mirror, iterations=6) & light
        front |= mirror
    # join the parts across their outlines and fill what they enclose
    front = ndimage.binary_closing(front, iterations=8)
    return ndimage.binary_fill_holes(front) & (a > 0)

def padded(img):
    H, W = img.shape[:2]
    t, sd = round(H * PAD_TOP), round(W * PAD_SIDE)
    out = np.zeros((H + t, W + 2 * sd, 4), np.float32)
    out[t:, sd:sd + W] = img
    return out

def captions(pose, fp):
    """The words and marks drawn beside 부기's head (안녕, Good!, 네..?,
    두두 등장): small dark shapes that do not touch 부기. Hats go behind them."""
    rgb, a = pose[..., :3], pose[..., 3]
    ink = (a > 128) & (rgb.max(2) < 90)
    whole = ndimage.binary_fill_holes(body_region(pose, share=.02))
    near = ndimage.binary_dilation(whole, iterations=6)
    lab, n = ndimage.label(ink)
    if n == 0:
        return np.zeros(a.shape, bool)
    touch = set(np.unique(lab[near & ink])) - {0}
    sizes = ndimage.sum(ink, lab, range(1, n + 1))
    upper = fp['top'] + .45 * fp['h']
    # the hair tuft and marks on the face sit over the head; words sit beside it
    hy, hx = np.nonzero(whole[: int(fp['top'] + .3 * fp['h'])])
    left, right = hx.min(), hx.max()
    keep = []
    for i, size in enumerate(sizes):
        if i + 1 in touch or size > 4000:
            continue
        ys, xs = np.nonzero(lab == i + 1)
        if ys.mean() < upper and not (left - 4 < xs.mean() < right + 4):
            keep.append(i + 1)
    return ndimage.binary_dilation(np.isin(lab, keep), iterations=2) & (a > 0)

def dress(pose_name, outfit_name, sleeves=False):
    pose = padded(load(pose_name))
    layer, fb, based, hw = clothes_of(outfit_name)
    body_o = body_region(based)
    fp = frame(body_region(pose))
    scale = fp['h'] / fb['h']
    stretch = 1.0
    dst = (fp['cy'], fp['cx'])
    bean = body_region(pose)
    if pose_name == 'hero':
        # Seen from below: a small head over a round belly. Match head top to
        # feet, then widen the clothes to the belly at the same height.
        whole = bean = body_region(pose, share=.02)
        fp = frame(whole)
        scale = fp['h'] / fb['h']
        row = int(fp['top'] + (fb['cy'] - fb['top']) * scale)
        xs = np.nonzero(whole[row])[0]
        xo = np.nonzero(body_o[int(fb['cy'])])[0]
        stretch = (xs.max() - xs.min()) / ((xo.max() - xo.min()) * scale)
        dst = (row, (xs.max() + xs.min()) / 2)
        fp['angle'] = fb['angle']
    moved = warp(layer, scale, -(fp['angle'] - fb['angle']),
                 (fb['cy'], fb['cx']), dst, pose.shape[:2], stretch)
    # where the clothes sit on the body vs above it (hats) vs beside (sleeves)
    region_o = np.zeros(layer.shape[:2], np.float32)
    grown = ndimage.binary_dilation(body_o, iterations=3)
    head = np.zeros_like(grown); head[: int(fb['top'] + .12 * fb['h'])] = True
    region_o[grown] = 1
    region_o[head & ~grown] = 2
    region_o[head & grown & (np.arange(layer.shape[0])[:, None] < fb['top'] + 6)] = 2
    rlayer = np.dstack([region_o] * 4)
    rmoved = warp(rlayer, scale, -(fp['angle'] - fb['angle']),
                  (fb['cy'], fb['cx']), dst, pose.shape[:2], stretch)[..., 0]
    body_p = ndimage.binary_dilation(body_region(pose), iterations=2)
    front = held(pose)
    on_body = (np.abs(rmoved - 1) < .5) & body_p & ~front
    on_head = np.abs(rmoved - 2) < .5
    alpha = moved[..., 3] / 255 * (on_body | on_head)
    out = pose.copy()
    out[..., :3] = moved[..., :3] * alpha[..., None] + pose[..., :3] * (1 - alpha[..., None])
    out[..., 3] = np.maximum(pose[..., 3], moved[..., 3] * (on_body | on_head))
    # keep the pose's own outlines, eyes and beak on top of the clothes
    rgb = pose[..., :3]
    ink = (pose[..., 3] > 200) & (rgb.max(2) < 60) & ~on_head
    face = (pose[..., 3] > 200) & (rgb[..., 0] > 200) & (rgb[..., 1] > 150) & (rgb[..., 2] < 90)
    face &= (np.arange(pose.shape[0])[:, None] < fp['top'] + .45 * fp['h'])
    top = ink & ~ndimage.binary_erosion(on_body, iterations=4) | face
    # the outlines around what 부기 holds stay on top as well
    top |= ink & ndimage.binary_dilation(front, iterations=6)
    out[top] = pose[top]
    out[front] = pose[front]
    words = captions(pose, fp)
    if hw['any']:
        bo = beak(based, fb)
        if pose_name == 'hero':
            # the beak is under a mask: go by the top of the head
            row = int(fp['top'] + .05 * fp['h'])
            xs = np.nonzero(bean[row])[0]
            bp = (fp['top'] + (bo[0] - fb['top']) * scale, (xs.min() + xs.max()) / 2)
        else:
            bp = beak(pose, fp)
        hm = warp(hw['head'], scale, -(fp['angle'] - fb['angle']), bo, bp, pose.shape[:2])
        cover = hm[..., 3] > 128
        if hw['hat']:
            # the hat replaces the glasses and hair tuft on top of the head
            rgb = out[..., :3]
            rows = np.arange(pose.shape[0])[:, None]
            zone = rows < fp['top'] + .2 * fp['h']
            red = (rgb[..., 0] > 190) & (rgb[..., 1] < 110) & (rgb[..., 2] < 110)
            ys, xs = np.nonzero(bean & (rows < fp['top'] + .08 * fp['h']))
            near = np.zeros_like(zone)
            near[: int(fp['top']) + 3, max(0, xs.min() - 40): xs.max() + 40] = True
            ink = rgb.max(2) < 80
            drop = ((zone & ndimage.binary_dilation(red, iterations=3)) | (near & (red | ink))) & ~cover & ~words
            out[drop] = 0
        a = hm[..., 3:4] / 255
        out[..., :3] = hm[..., :3] * a + out[..., :3] * (1 - a)
        out[..., 3] = np.maximum(out[..., 3], hm[..., 3])
        if hw['hat']:
            # bits of the hair tuft and glasses that still peek out from under
            # the hat: small pieces against its edge, above the hat's middle
            hat = hm[..., 3] > 0
            hy = np.nonzero(cover.any(1))[0]
            mid = hy.min() + .6 * (hy.max() - hy.min())
            edge = ndimage.binary_dilation(hat, iterations=8)
            bits = (out[..., 3] > 0) & ~hat & ~words
            lab, n = ndimage.label(bits, structure=np.ones((3, 3)))
            for i, piece in enumerate(ndimage.find_objects(lab), 1):
                mine = lab[piece] == i
                if (piece[0].stop <= mid and mine.sum() < 3000
                        and (edge[piece] & mine).any()):
                    out[piece][mine] = 0
        # where the words cross a hat, a white edge keeps them apart from it
        letters = words & (pose[..., 3] > 128)
        halo = ndimage.binary_dilation(letters, iterations=3) & ~letters & cover
        out[halo] = (255, 255, 255, 255)
    # the words beside 부기 stay readable on top of hats
    a = pose[..., 3:4] / 255 * words[..., None]
    out[..., :3] = pose[..., :3] * a + out[..., :3] * (1 - a)
    out[..., 3] = np.maximum(out[..., 3], pose[..., 3] * words)
    return Image.fromarray(out.clip(0, 255).astype(np.uint8), 'RGBA')

if __name__ == '__main__':
    # python3 tools/dress.py OUT_DIR outfit_9:cheer outfit_6:hello ...
    # Needs numpy, scipy and Pillow. The app's copies are renamed to the
    # outfit ids (outfit_9 -> hanbok) and saved as 256-colour PNGs.
    out_dir = sys.argv[1]
    for arg in sys.argv[2:]:
        outfit, p = arg.split(':')
        dress(p, outfit).save(os.path.join(out_dir, f'{outfit}_{p}.png'))
