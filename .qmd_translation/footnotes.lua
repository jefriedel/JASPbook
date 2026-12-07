-- footnotes.lua  (conversion filter, used by tex_to_qmd.sh — run it last)
-- Pandoc normally writes footnotes as [^1] in the text and puts every "[^1]: ..." at the
-- END of the chapter. After splitting into sections, the definitions all land in the last
-- section file, far from where they're used — editors that open one file at a time (e.g.
-- the visual editor) then drop them. Inline notes keep each note inside its own sentence:
--     ...they were worried about being sued!^[Earlier versions of these notes ...]
-- and have no numbers, so combining sections from different chapters can't clash.
--
-- Inline notes can only hold one paragraph; longer notes are left as [^n] and
-- tex_to_qmd.sh's --reference-location=block puts them right after their paragraph.

function Note(note)
  local blocks = note.content
  if #blocks ~= 1 or (blocks[1].t ~= "Para" and blocks[1].t ~= "Plain") then
    return nil
  end
  local md = pandoc.write(pandoc.Pandoc({ pandoc.Plain(blocks[1].content) }), "markdown",
                          { wrap_text = "wrap-none" })
  md = md:gsub("%s+$", "")
  return pandoc.RawInline("markdown", "^[" .. md .. "]")
end
