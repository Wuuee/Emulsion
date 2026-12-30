# Emulsion 1.4 · Print model and verification

**Question.** Why did the 1.1 stocks look alike? The projection normalizes each layer and the conversion places each layer's minimum and middle gray at common display values with fixed channel slopes. All three stocks map 118 gray to (118,118,118). The resulting tone and color depend on the profiles but the conversion omits the dyes, base mask, printing light, paper and scan. The [1.1 path](Emulsion.swiftpm/Studio.swift) stays available for direct comparison and replay.

## What the modes measure

The new tables sample [spektrafilm at 3bb2c2d](https://github.com/andreavolpato/spektrafilm/tree/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/src/spektrafilm) by Andrea Volpato. The separate generator uses the 0.3.4 external program with complete color negative profiles and Kodak Portra Endura. The reduced 1.1 JSONs still drive the plots and legacy conversion. The iPad interpolates computed samples. It does not execute a desktop renderer or recover scene spectra.

1. Inputs are already exposed SDR sRGB. Decode once, apply one luminance-based inverse tone approximation and preserve ratios. To limit color noise in near-black JPEGs the input chroma weight increases smoothly from zero to one between maximum sRGB codes 0 and 8. The gray target curve uses a quadratic through paper black, a middle anchor at 0.184 and the scan of unit exposure. Its inverse uses the running maximum of the weighted encoded gray ramp averaged across the original Portra 400, Ektar 100 and Pro 400H neutral prints. This approximation addresses double tone mapping. It is shared across all eight tables.
2. The iPad applies manual channel gains, optional glow, user saturation and relative exposure in linear light. ISO is descriptive. No automatic exposure or per-image white balancing occurs. The cube uses log1p(64x)/log(1025) over 0…16 per channel, clipped outside that domain. B is fastest. Each 49³ node stores little-endian RGB16. Four-node tetrahedral interpolation keeps grays on the diagonal. The shared 4097-value float32 input table is sampled on sqrt(luminance).
3. The external calculation uses Hanatos 2025 reconstruction with the default adaptation window, spectral sensitivities, development, local DIR interlayer coupling, dye plus base transmission, filtered TH-KG3 enlarger illumination and the paper's own response. DIR coefficients are shared reference approximations, not measured independently for each stock. Spatial diffusion and random effects are disabled with LUT mode. The enlarger and scanner use spectral evaluations, with their internal 3D LUT accelerators off.
4. The enlarger normalizes print exposure at gray with the reference geometric mean. The paper is viewed under D50, converted to sRGB and compressed with the upstream CAM16-UCS settings. Encoded values are scaled by the common mean neutral scan reference at exposure 16 and receive a shared smooth shoulder above 0.97. The iPad's contrast, additional highlight roll-off and repeatable grain follow. Optional grain and glow remain generic effects.
5. **Neutral** keeps the [reference filtration](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/src/spektrafilm/data/filters/neutral_print_filters.json). **Proof 25%** moves each M/Y pair one quarter toward the original three-stock mean, before spectral printing. C stays zero. The fraction is an engineering choice, limited here to less than 5.4 units of change per filter. Fully shared filters produced severe gray-axis casts. Differences in Proof include residual printer balance. Do not interpret greater separation as evidence of increased stock fidelity.

| Film | Neutral M / Y | Proof M / Y |
| --- | --- | --- |
| Kodak Portra 400 | 51.568 / 52.534 | 51.972 / 50.893 |
| Kodak Ektar 100 | 74.444 / 60.742 | 69.129 / 57.049 |
| Fujifilm Pro 400H | 33.538 / 24.635 | 38.450 / 29.969 |
| Kodak Gold 200 | 58.661 / 55.552 | 57.292 / 53.157 |

Gold uses the [full 0.3.2 Gold negative](https://github.com/andreavolpato/spektrafilm/blob/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc/src/spektrafilm/data/profiles/kodak_gold_200.json) and the same Endura process. Freezing the three existing reference films avoids rebalancing old projects. The six previous tables and SDR shaper must match their Build 17 hashes. The test also reconstructs the old fixture without the Gold blocks and verifies its original checksum.

Full precision, hashes, domain and upstream revision are recorded in [print.json](Emulsion.swiftpm/FilmData/print.json). These are community reconstructions. Absolute accuracy would need controlled exposures on real stock with a specified process, paper, scan and color reference. A neutral print of different stocks can legitimately be close.

## Reproduce offline assets

The optional [generator](tools/bake_print.py) is a separate GPL-3.0-only Python client of spektrafilm. No Python or upstream runtime code enters the Xcode app or Playground. Use a clean external checkout of the revision above and Python 3.13.5. Install the core dependencies from the upstream pyproject.toml into an isolated environment, omitting GUI tools if desired. The reference setup used NumPy 2.4.6, SciPy 1.17.1, colour-science 0.4.7, Numba 0.64.0, OpenImageIO 3.1.14.1 (1.4 bake), scikit-image 0.26.0 and pyFFTW 0.15.1.

Run in a disposable copy of Emulsion. The generator overwrites only the reduced Gold profile, the generated tables, their manifest and the numerical fixture. Its inputs are synthetic RGB coordinates and source data. Verify the upstream revision before running. Review numerical results before accepting rebuilt assets because platform rounding can change bytes.

```sh
test "$(git -C "$SPEKTRAFILM" rev-parse HEAD)" = 3bb2c2d2801ff68b92019cf1dbcbb133d60832bc || exit 1
PYTHONPATH="$SPEKTRAFILM/src" OPENBLAS_NUM_THREADS=1 NUMBA_NUM_THREADS=4 python tools/bake_print.py
python verify_swift.py --assets
python -m unittest -v test_preview test_print
```

The direct fixture evaluates all 256 gray codes and 512 independent RGB combinations at −2, −1, 0, +1, +2 EV without interpolating Emulsion's tables. Stored order is Proof, Neutral, then Portra, Ektar, Pro 400H, Gold within each mode. The simulator and NumPy checks require maximum channel error ≤2 codes, 99th percentile ≤1 and mean ≤0.16 per print. The 0 EV gray ramp must remain monotone with at least 28 distinct shadow triplets (0–31) and 31 highlight triplets (224–255). The 1.1 and HP5 tests still run separately. These checks measure implementation accuracy against the chosen model.

## Attribution

Tables, shared shaper, print metadata and direct fixture are derived from spektrafilm, © 2026 Andrea Volpato, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). See the [unmodified notice](Emulsion.swiftpm/FilmData/SPEKTRAFILM_LICENSE.txt) and [modifications](Emulsion.swiftpm/FilmData/CHANGELOG.txt). Codex performed this investigation and implementation. The model and print choices have no manufacturer endorsement.
