-- UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
--[[--
The animations of UniOS as formulas: plain data, one entry each, the first is the default (masih, 2026-12-30: one kind of animation for
everything, made of mathematics; anybody can develop another one). What others develop is a .formulas file (apps/kos/formulafield.lua) in <Q>/formulas,
not an entry here: it can use every formula, not only this one, and IntelliJ shows it while it is written.

    u(k; y, x) = keep · sum W(j, i) · (u + noise)(k - 1; y + up + j, x + i)          all sides joined, whole numbers 0 … 255, rounded down

    formula     the same for people, in LaTeX
    weights     W, 3 by 3, row by row, in parts of their sum. Fourier's equation of heat, du/dt = a (d²u/dx² + d²u/dy²), in steps:
                1 2 1  2 12 2  1 2 1 (of 24) is a = 1/6 of a cell's area in a frame. Must not be negative.
    up          rows that everything rises in each frame; 0 is heat that only spreads
    keep        what is left of the heat after a frame, in parts of 256; below 256, or the fire never comes to rest in its circle
    spark       heat of a spark (the noise), added before the heat spreads
    sparks      how many cells of 1000 get one in each frame, for each degree of heat (1 to 9 in the program)
    bright      how the heat is seen: level = min(3, u · bright / 256), rounded down
    frames      after so many frames, times n, it begins again without a seam
]]
return {
    { id = "fire", formula = "u_k = 0.96 (1 + \\nabla^2/6)(u_{k-1} + \\xi_k)",
        weights = { 1, 2, 1, 2, 12, 2, 1, 2, 1 }, up = 0, keep = 246, spark = 255, sparks = 1, bright = 14, frames = 2 },
}
