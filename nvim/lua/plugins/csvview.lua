return {
  {
    "hat0uma/csvview.nvim",
    -- Auto-start in csv/tsv files; commands to toggle manually
    ft = { "csv", "tsv", "tabular" },
    cmd = { "CsvViewEnable", "CsvViewDisable", "CsvViewToggle" },
    opts = {
      -- Auto-detects delimiter (comma, tab, semicolon, pipe); override per file if wrong
      parser = {
        delimiter = { default = ",", lazy = false },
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
        -- Jump between fields
        cursor_field_inner_start = { "gh", mode = { "n", "o", "x" } },
        cursor_field_inner_end = { "gl", mode = { "n", "o", "x" } },
        cursor_field_next = { "gn", mode = { "n", "o", "x" } },
        cursor_field_prev = { "gp", mode = { "n", "o", "x" } },
        -- Text objects: if/af for inner/outer field (needs treesitter)
        textobject_field_inner = { "if", mode = { "n", "o", "x" } },
        textobject_field_outer = { "af", mode = { "n", "o", "x" } },
      },
    },
  },
}
