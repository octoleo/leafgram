// Shape one UTF-8 cluster per line. Emit one unpacked 24 × 24 bit mask,
// or an empty line for a missing glyph. Only the maintenance tool uses
// these libraries. Papergram on the reader draws packaged image tiles.
#include <cairo-ft.h>
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_MULTIPLE_MASTERS_H
#include <hb-ft.h>

#include <algorithm>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>

namespace {
constexpr int side = 24;
constexpr int scale = 4;
constexpr int px = side * scale;

struct Font {
    FT_Library library = nullptr;
    FT_Face face = nullptr;

    void open(const char *path) {
        FT_Fixed weight = 485L << 16;
        if (FT_Init_FreeType(&library) || FT_New_Face(library, path, 0, &face)
            || FT_Set_Var_Design_Coordinates(face, 1, &weight)
            || FT_Set_Pixel_Sizes(face, 0, 120)) {
            throw std::runtime_error("Cannot load the pinned variable WOFF2 font");
        }
    }

    ~Font() {
        if (face) FT_Done_Face(face);
        if (library) FT_Done_FreeType(library);
    }
};

unsigned shape(hb_font_t *font, const std::string &cluster) {
    auto *buffer = hb_buffer_create();
    hb_buffer_add_utf8(buffer, cluster.c_str(), -1, 0, -1);
    hb_buffer_guess_segment_properties(buffer);
    hb_shape(font, buffer, nullptr, 0);
    unsigned count = 0;
    auto *info = hb_buffer_get_glyph_infos(buffer, &count);
    unsigned id = count == 1 ? info[0].codepoint : 0;
    hb_buffer_destroy(buffer);
    return id;
}

std::string mask(cairo_t *g, cairo_surface_t *surface, unsigned id) {
    if (!id) return {};
    cairo_set_source_rgb(g, 1, 1, 1);
    cairo_paint(g);
    cairo_set_source_rgb(g, 0, 0, 0);

    // Fit the ink bounds rather than the advance. The remaining padding
    // keeps small marks visible after XTApp's nearest-neighbour scaling.
    cairo_glyph_t glyph{id, 0, 0};
    cairo_text_extents_t extents{};
    cairo_set_font_size(g, px);
    cairo_glyph_extents(g, &glyph, 1, &extents);
    double size = std::max(extents.width, extents.height);
    if (size <= 0) return {};
    cairo_set_font_size(g, px * (px - 1.5 * scale) / size);
    cairo_glyph_extents(g, &glyph, 1, &extents);
    glyph.x = (px - extents.width) / 2 - extents.x_bearing;
    glyph.y = (px - extents.height) / 2 - extents.y_bearing;
    cairo_show_glyphs(g, &glyph, 1);
    cairo_surface_flush(surface);
    if (cairo_status(g) != CAIRO_STATUS_SUCCESS || cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS)
        throw std::runtime_error("Cairo failed to rasterize an emoji");

    auto *data = cairo_image_surface_get_data(surface);
    int stride = cairo_image_surface_get_stride(surface);
    std::string bits;
    bits.reserve(side * side);
    for (int y = 0; y < px; y += scale) {
        for (int x = 0; x < px; x += scale) {
            // Cairo's ARGB32 is native-endian. Use the green channel of
            // the opaque grayscale surface for the 4 × 4 area average.
            int total = 0;
            for (int dy = 0; dy < scale; ++dy) {
                auto *row = reinterpret_cast<const unsigned int *>(data + (y + dy) * stride);
                for (int dx = 0; dx < scale; ++dx) total += (row[x + dx] >> 8) & 255;
            }
            bits += total < scale * scale * 150 ? '1' : '0';
        }
    }
    return bits;
}
}  // namespace

int main(int argc, char **argv) try {
    if (argc != 2) throw std::runtime_error("Expected one font path");
    Font font;
    font.open(argv[1]);
    std::unique_ptr<hb_font_t, decltype(&hb_font_destroy)> hb(
        hb_ft_font_create_referenced(font.face), hb_font_destroy);
    std::unique_ptr<cairo_font_face_t, decltype(&cairo_font_face_destroy)> face(
        cairo_ft_font_face_create_for_ft_face(font.face, FT_LOAD_NO_HINTING), cairo_font_face_destroy);
    std::unique_ptr<cairo_surface_t, decltype(&cairo_surface_destroy)> surface(
        cairo_image_surface_create(CAIRO_FORMAT_ARGB32, px, px), cairo_surface_destroy);
    std::unique_ptr<cairo_t, decltype(&cairo_destroy)> g(cairo_create(surface.get()), cairo_destroy);
    cairo_set_font_face(g.get(), face.get());
    std::string cluster;
    while (std::getline(std::cin, cluster)) {
        std::cout << mask(g.get(), surface.get(), shape(hb.get(), cluster)) << '\n';
    }
    return std::cin.eof() && std::cout.good() ? 0 : 1;
} catch (const std::exception &error) {
    std::cerr << error.what() << '\n';
    return 1;
}
