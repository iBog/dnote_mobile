from PIL import Image, ImageDraw
import os

SF = 4          # supersampling factor for anti-aliasing
SIZE = 1024     # output size

TOP = (255, 255, 255)          # white top face
LEFT = (195, 208, 255)         # light indigo left face
RIGHT = (143, 165, 251)        # medium indigo right face

def draw_cube(draw, cx, cy, r):
    cx, cy, r = cx*SF, cy*SF, r*SF
    A = (cx, cy - r//2)
    B = (cx + r, cy)
    C = (cx, cy + r//2)
    D = (cx - r, cy)
    bottom = (cx, cy + 3*r//2)
    B_down = (cx + r, cy + r)
    D_down = (cx - r, cy + r)
    draw.polygon([A, B, C, D], fill=TOP)                       # top
    draw.polygon([B, C, bottom, B_down], fill=RIGHT)           # right
    draw.polygon([D, C, bottom, D_down], fill=LEFT)            # left

def gradient(size, c_top, c_bottom):
    img = Image.new("RGB", (size, size))
    d = ImageDraw.Draw(img)
    for y in range(size):
        t = y / (size - 1)
        color = tuple(int(c_top[i] + (c_bottom[i] - c_top[i]) * t) for i in range(3))
        d.line([(0, y), (size, y)], fill=color)
    return img

os.makedirs("assets/images", exist_ok=True)

# ---- Full-bleed launcher icon ----
big = SIZE * SF
bg = gradient(big, (108, 134, 247), (54, 79, 199))   # #6C86F7 -> #364FC7
d = ImageDraw.Draw(bg)
draw_cube(d, 512, 352, 320)
icon = bg.resize((SIZE, SIZE), Image.LANCZOS)
icon.save("assets/images/cube_logo.png")
print("wrote assets/images/cube_logo.png", icon.size)

# ---- Adaptive icon foreground (transparent) ----
fg = Image.new("RGBA", (big, big), (0, 0, 0, 0))
d = ImageDraw.Draw(fg)
draw_cube(d, 512, 392, 240)
fg = fg.resize((SIZE, SIZE), Image.LANCZOS)
fg.save("assets/images/cube_logo_foreground.png")
print("wrote assets/images/cube_logo_foreground.png", fg.size)
