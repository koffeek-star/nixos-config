-- ASUS ROG Strix XG27AQDMG (2560x1440 @ 240Hz)
hl.monitor({
  output = "DP-1",
  mode = "2560x1440@239.97",
  position = "0x0",
  scale = 1.0,
})

-- Fallback for any additional monitor connected later
hl.monitor({
  output = "",
  mode = "preferred",
  position = "auto",
  scale = 1.0,
})
