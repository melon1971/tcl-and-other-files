#!/usr/bin/python3
"""Render an SVG to PNG with the system librsvg + cairo (ctypes; no extra packages). render.py in.svg out.png SIZE"""
import ctypes
import sys

rsvg = ctypes.CDLL('librsvg-2.so.2')
cairo = ctypes.CDLL('libcairo.so.2')


class Rect(ctypes.Structure):
    _fields_ = [('x', ctypes.c_double), ('y', ctypes.c_double), ('width', ctypes.c_double), ('height', ctypes.c_double)]


rsvg.rsvg_handle_new_from_file.restype = ctypes.c_void_p
rsvg.rsvg_handle_new_from_file.argtypes = [ctypes.c_char_p, ctypes.c_void_p]
rsvg.rsvg_handle_render_document.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(Rect), ctypes.c_void_p]
cairo.cairo_image_surface_create.restype = ctypes.c_void_p
cairo.cairo_create.restype = ctypes.c_void_p
cairo.cairo_create.argtypes = [ctypes.c_void_p]
cairo.cairo_surface_write_to_png.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
cairo.cairo_destroy.argtypes = [ctypes.c_void_p]
cairo.cairo_surface_destroy.argtypes = [ctypes.c_void_p]


def render(src, dst, size):
    h = rsvg.rsvg_handle_new_from_file(src.encode(), None)
    if not h:
        raise SystemExit(f'cannot read {src}')
    surf = cairo.cairo_image_surface_create(0, size, size)       # CAIRO_FORMAT_ARGB32
    cr = cairo.cairo_create(surf)
    if not rsvg.rsvg_handle_render_document(h, cr, ctypes.byref(Rect(0, 0, size, size)), None):
        raise SystemExit(f'cannot render {src}')
    cairo.cairo_destroy(cr)
    if cairo.cairo_surface_write_to_png(surf, dst.encode()) != 0:
        raise SystemExit(f'cannot write {dst}')
    cairo.cairo_surface_destroy(surf)


if __name__ == '__main__':
    render(sys.argv[1], sys.argv[2], int(sys.argv[3]))
