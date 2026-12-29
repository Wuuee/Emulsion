"""Run python preview.py for a local desktop demo. No network or file writes."""
import io
import tkinter as tk
from tkinter import filedialog, messagebox
import numpy as np
from PIL import Image, ImageDraw, ImageOps, ImageTk, ImageCms
from print_engine import print_rgb, COLORS
from reference import FILMS, model, lookup, bake


def sample():
    image = Image.new('RGB', (768,432), '#a5b7bd')
    d = ImageDraw.Draw(image)
    d.ellipse((464,46,643,225), '#ffcd72')
    d.rectangle((0,205,767,431), '#265458')
    for i in range(18):
        s = (175-8*i)//2
        d.rectangle((554-s,211+10*i,554+s,214+10*i), '#eca660')
    d.rectangle((0,87,257,431), '#b64022')
    d.rectangle((258,87,324,431), '#f3d6a8')
    d.ellipse((65,142,185,262), '#202632')
    d.rectangle((65,202,185,431), '#202632')
    for i in range(16):
        d.rectangle((48*i,410,48*i+47,431), (17*i,)*3)
    return image


def load_photo(path):
    with Image.open(path) as im:
        im.thumbnail((768, 768))
        src = ImageOps.exif_transpose(im)
        src.thumbnail((768,432))
        icc = src.info.get('icc_profile')
        if icc:
            return ImageCms.profileToProfile(src, ImageCms.ImageCmsProfile(io.BytesIO(icc)),
                                             ImageCms.createProfile('sRGB'), outputMode='RGB')
        return src.convert('RGB')


def render(im, shift, ev, green=0, blue=0, stock='studio', mode='proof'):
    if stock in COLORS and mode is not None:
        return Image.fromarray(print_rgb(np.asarray(im.convert("RGB")), stock, mode, ev))
    b,w,tone = model(stock, shift, green, blue)
    a = np.asarray(im, np.float32)/255
    linear = np.where(a <= .04045, a/12.92, ((a+.055)/1.055)**2.4)
    result = lookup(bake(tone,ev,1025), linear @ (b.T @ w).astype('f'))
    return Image.fromarray(np.rint(255*result).clip(0,255).astype('uint8'))


def main():
    root = tk.Tk()
    root.title('Emulsion   /   Film stocks')
    bg,fg,accent = '#191917','#f1ebdf','#e7a761'
    root.configure(bg=bg)
    source = sample()
    pending = None
    peak = tk.IntVar(value=620)
    green = tk.IntVar(value=535)
    blue = tk.IntVar(value=450)
    exposure = tk.DoubleVar(value=0)
    original = tk.BooleanVar()
    choices = {v: k for k, v in FILMS.items()}
    choices['Studio · synthetic'] = 'studio'
    stock = tk.StringVar(value=next(iter(choices)))
    modes = {"Proof 25%": "proof", "Neutral": "neutral", "1.1": None}
    balance = tk.StringVar(value="Proof 25%")
    peak_sliders = []
    bar = tk.Frame(root,bg=bg)
    bar.pack(fill='x',padx=16,pady=10)
    tk.Label(bar,text='Emulsion',font=('Segoe UI',18,'bold'),fg=fg,bg=bg).pack(side='left')
    screen = tk.Canvas(root,width=768,height=432,highlightthickness=0,bg='#111110')
    screen.pack(padx=16)
    frame = screen.create_image(384,216)
    def update():
        nonlocal pending
        pending = None
        selected = choices[stock.get()]
        for slider in peak_sliders:
            slider.configure(state='normal' if selected == 'studio' else 'disabled')
        printer.configure(state='normal' if selected in COLORS else 'disabled')
        try:
            result = source if original.get() else render(source, peak.get()-620, exposure.get(),
                                                         green.get()-535, blue.get()-450, selected, modes[balance.get()])
        except (OSError, KeyError, ValueError) as exc:
            screen.itemconfigure(frame, image="")
            messagebox.showerror("Missing or damaged film data", str(exc))
            return
        screen.photo = ImageTk.PhotoImage(result)
        screen.itemconfigure(frame,image=screen.photo)
    def queue(*args):
        nonlocal pending
        if pending is not None:
            root.after_cancel(pending)
        pending = root.after(75,update)
    def choose():
        nonlocal source
        path = filedialog.askopenfilename(filetypes=[('Photos','*.jpg *.jpeg *.png *.tif *.tiff')])
        if path:
            try:
                source = load_photo(path)
            except (ValueError,OSError,ImageCms.PyCMSError,Image.DecompressionBombError) as exc:
                messagebox.showerror('Cannot load image', str(exc))
                return
            original.set(False)
            queue()
    def reset():
        peak.set(620)
        green.set(535)
        blue.set(450)
        exposure.set(0)
        original.set(False)
        queue()
    tk.OptionMenu(bar, stock, *choices, command=queue).pack(side='left', padx=12)
    printer = tk.OptionMenu(bar, balance, *modes, command=queue)
    printer.pack(side='left')
    tk.Label(root, text='Endura  ·  Proof shares 25% of filter settings. Neutral balances each film. 1.1 uses the old conversion.',
             bg=bg, fg=fg).pack(after=screen, pady=4)
    for label,action in [('Reset', reset), ('Open photo',choose)]:
        tk.Button(bar,text=label,command=action,bg=fg,relief='flat',padx=10).pack(side='right',padx=5)
    tk.Checkbutton(bar,text='Original',variable=original,command=queue,bg=bg,fg=fg,
                   selectcolor=bg).pack(side='right',padx=8)
    for title,var,start,end,step in [('Red peak (nm)',peak,570,670,1),('Green peak (nm)',green,505,565,1),('Blue peak (nm)',blue,400,500,1),('Exposure (EV)',exposure,-2,2,.1)]:
        slider = tk.Scale(root,label=title,variable=var,from_=start,to=end,resolution=step,orient='horizontal',
                 command=queue,bg=bg,fg=fg,troughcolor=accent,highlightthickness=0)
        slider.pack(fill='x',padx=16,pady=4)
        if var is not exposure:
            peak_sliders.append(slider)
    queue()
    root.mainloop()


if __name__ == '__main__':
    main()
