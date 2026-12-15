# Builds the 13 official avatars from the official NovaMeet logo: logo + a theme-coloured ring. Output: backend/data/official-avatars/*.jpg
from PIL import Image, ImageDraw
SRC = "ios-novameet/NovaMeet/Assets.xcassets/AppIcon.appiconset/icon.png"
OUT = "backend/data/official-avatars/"
RINGS = {"novameet":None,"novameet.official":"#00BFFF","nova.funny":"#FFC53D","nova.beauty":"#FF2EA6","nova.fashion":"#B026FF",
 "nova.gaming":"#39FF88","nova.food":"#FF7A2E","nova.animals":"#8BD450","nova.buzz":"#FF3B5C","nova.sport":"#3A7BFF",
 "nova.travel":"#2EE6D6","nova.music":"#C86BFF","nova.world":"#5B8CFF"}
base = Image.open(SRC).convert("RGB").resize((512,512), Image.LANCZOS)
for handle, ring in RINGS.items():
    im = base.copy()
    if ring:
        d = ImageDraw.Draw(im)
        d.ellipse((10,10,502,502), outline=ring, width=18)
    im.save(OUT + handle + ".jpg", quality=86)
