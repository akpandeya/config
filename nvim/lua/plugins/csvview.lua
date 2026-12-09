return {
  {
    "hat0uma/csvview.nvim",
    -- Auto-start in csv/tsv files; commands to toggle manually
    ft = { "csv", "tsv", "tabular" },
    cmd = { "CsvViewEnable", "CsvViewDisable", "CsvViewToggle" },
    opts = {
      -- Auto-detects delimiter (comma, tab, semicolon, pipe) — handled by defaults
      parser = {
        comments = { "#", "//" },
      },
      view = {
        -- Column widths adapt to content, min/max bounds keep it readable
        min_column_width = 5,
        spacing = 2,
        -- First row stays visible when scrolling long files
        sticky_header = { enabled = true, separator = "|" },
      },
      keymaps = {
        -- Jump between fields (action names must match the plugin's presets)
        jump_next_field_start = { "gn", mode = { "n", "o", "x" } },
        jump_prev_field_start = { "gp", mode = { "n", "o", "x" } },
        jump_next_field_end = { "gl", mode = { "n", "o", "x" } },
        jump_prev_field_end = { "gh", mode = { "n", "o", "x" } },
        -- Text objects: if/af for inner/outer field (needs treesitter)
        textobject_field_inner = { "if", mode = { "n", "o", "x" } },
        textobject_field_outer = { "af", mode = { "n", "o", "x" } },
      },
    },
  },
}
