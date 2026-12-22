-- Inline image rendering via the kitty graphics protocol (works in kitty,
-- wezterm and ghostty). Opening a .png/.jpg from oil or a buffer renders the
-- actual image in the terminal.
return {
  {
    "folke/snacks.nvim",
    opts = {
      image = {
        enabled = true,
        -- backend is auto-detected; kitty is supported out of the box
      },
    },
  },
}
