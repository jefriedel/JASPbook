# Book conversion helper — a point-and-click front end for the scripts in this folder.
#
# Run it: open this file in Positron and press "Run App" (or, from the repo root in R:
#   shiny::runApp(".qmd_translation")
# Everything it does is an ordinary script call or git command; the exact command and its
# output appear in the log at the bottom of each tab.

library(shiny)
library(bslib)

# ---- setup -----------------------------------------------------------------------------

# repo root, wherever the app was launched from
root <- system2(
  "git",
  c("-C", shQuote(getwd()), "rev-parse", "--show-toplevel"),
  stdout = TRUE,
  stderr = FALSE
)
if (length(root) == 0) {
  stop("Run this app from inside the JASPbook repository.")
}

# GUI apps don't always see the shell PATH: add Quarto (bundled with Positron) and Homebrew
extra_path <- c(
  "/Applications/Positron.app/Contents/Resources/app/quarto/bin",
  "/opt/homebrew/bin",
  "/usr/local/bin",
  "/Library/TeX/texbin"
)
Sys.setenv(
  PATH = paste(
    c(Sys.getenv("PATH"), extra_path[dir.exists(extra_path)]),
    collapse = ":"
  )
)

p <- function(...) file.path(root, ...)
not_chapters <- c(
  "header",
  "contentstyle",
  "tableofcontents",
  "titlepage",
  "copyright"
)

# run a shell command in the repo root; returns the transcript text
run <- function(cmd) {
  out <- suppressWarnings(system2(
    "bash",
    c("-c", shQuote(paste("cd", shQuote(root), "&&", cmd))),
    stdout = TRUE,
    stderr = TRUE
  ))
  status <- attr(out, "status")
  paste0(
    "$ ",
    cmd,
    "\n",
    paste(out, collapse = "\n"),
    if (!is.null(status) && status != 0) {
      paste0("\n[exit status ", status, "]")
    } else {
      ""
    }
  )
}

valid_name <- function(x) grepl("^[A-Za-z0-9][A-Za-z0-9_-]*$", x)

# ---- reading project state ---------------------------------------------------------------

tex_chapters <- function() {
  f <- sub("\\.tex$", "", basename(list.files(p("tex"), pattern = "\\.tex$")))
  setdiff(f, not_chapters)
}

section_order <- function(ch) {
  f <- p("qmd", ".sections", ch, "_order.txt")
  if (file.exists(f)) readLines(f) else character()
}

heading_of <- function(file) {
  h <- grep("^#{1,3} ", readLines(file, warn = FALSE), value = TRUE)[1]
  if (is.na(h)) {
    return("(intro text)")
  }
  trimws(sub("\\s*\\{#.*\\}\\s*$", "", sub("^#+ ", "", h)))
}

# my section files: name, upstream key, edited?, which chapter files include it
my_sections <- function() {
  files <- sort(list.files(
    p("qmd", "_sections"),
    pattern = "\\.qmd$",
    full.names = TRUE
  ))
  if (!length(files)) {
    return(data.frame())
  }
  chapter_files <- list.files(p("qmd"), pattern = "\\.qmd$", full.names = TRUE)
  includes <- lapply(chapter_files, readLines, warn = FALSE)
  do.call(
    rbind,
    lapply(files, function(f) {
      lines <- readLines(f, warn = FALSE)
      key <- sub("^<!-- upstream: (.*) -->$", "\\1", lines[1])
      if (identical(key, lines[1])) {
        key <- NA
      }
      base <- if (!is.na(key)) {
        p("qmd", ".sections", paste0(key, ".qmd"))
      } else {
        ""
      }
      edited <- if (nzchar(base) && file.exists(base)) {
        !identical(lines[-1], readLines(base, warn = FALSE))
      } else {
        NA
      }
      rel <- paste0("_sections/", basename(f))
      used_in <- basename(chapter_files)[vapply(
        includes,
        function(x) any(grepl(rel, x, fixed = TRUE)),
        logical(1)
      )]
      data.frame(
        file = basename(f),
        upstream = ifelse(is.na(key), "(none)", key),
        edited = ifelse(is.na(edited), "?", ifelse(edited, "yes", "no")),
        `included in` = if (length(used_in)) {
          paste(used_in, collapse = ", ")
        } else {
          "— not included —"
        },
        check.names = FALSE
      )
    })
  )
}

adopted_keys <- function() {
  s <- my_sections()
  if (!nrow(s)) {
    return(setNames(character(), character()))
  }
  setNames(s$file, s$upstream)
}

chapter_qmds <- function() {
  sort(setdiff(
    basename(list.files(p("qmd"), pattern = "\\.qmd$")),
    "abstract.qmd"
  ))
}

suggest_name <- function(ch, label) {
  num <- sub("^chapter(\\d+).*", "\\1", ch)
  stem <- gsub("-", "_", sub("^sec-", "", label))
  if (grepl("^\\d+$", num)) paste0(num, "_", stem) else stem
}

# ---- UI ----------------------------------------------------------------------------------

log_box <- function(id) div(class = "mt-3", h6("Log"), verbatimTextOutput(id))

ui <- page_navbar(
  title = "JASPbook conversion",
  theme = bs_theme(version = 5, preset = "cosmo"),

  nav_panel(
    "1 · Convert chapter",
    layout_columns(
      col_widths = c(5, 7),
      card(
        selectInput("conv_ch", "LaTeX chapter", choices = NULL, width = "100%"),
        checkboxInput(
          "conv_png",
          "Also make PNGs for this chapter's figures",
          TRUE
        ),
        actionButton("conv_go", "Convert", class = "btn-primary"),
        helpText(
          "Safe to repeat: if sections were already adopted from this chapter,",
          "the change is merged into them (rebuild_chapter.sh)."
        )
      ),
      card(
        card_header("Sections in this chapter"),
        tableOutput("conv_sections")
      )
    ),
    log_box("log_conv")
  ),

  nav_panel(
    "2 · Adopt section",
    layout_columns(
      col_widths = c(5, 7),
      card(
        selectInput(
          "ad_ch",
          "Converted chapter",
          choices = NULL,
          width = "100%"
        ),
        selectInput("ad_sec", "Section", choices = NULL, width = "100%"),
        textInput(
          "ad_name",
          "Name for my copy (qmd/_sections/<name>.qmd)",
          width = "100%"
        ),
        selectInput(
          "ad_into",
          "Add an include line to",
          choices = NULL,
          width = "100%"
        ),
        actionButton("ad_go", "Adopt section", class = "btn-primary")
      ),
      card(
        card_header("Preview (first lines)"),
        verbatimTextOutput("ad_preview")
      )
    ),
    log_box("log_ad")
  ),

  nav_panel(
    "3 · My sections",
    layout_columns(
      col_widths = c(5, 7),
      card(
        selectInput("my_file", "Section file", choices = NULL, width = "100%"),
        textInput("my_newname", "New name", width = "100%"),
        actionButton(
          "my_rename",
          "Rename (git mv + fix includes)",
          class = "btn-primary"
        ),
        hr(),
        checkboxInput(
          "my_confirm",
          "Yes, remove this file and its include lines",
          FALSE
        ),
        actionButton(
          "my_delete",
          "Delete section",
          class = "btn-outline-danger"
        )
      ),
      card(card_header("All my sections"), tableOutput("my_table"))
    ),
    log_box("log_my")
  ),

  nav_panel(
    "4 · Upstream & checks",
    card(
      layout_column_wrap(
        width = 1 / 4,
        actionButton("up_pull", "Pull upstream edits", class = "btn-primary"),
        actionButton("up_status", "Git status"),
        actionButton("up_terms", "Key terms without definitions"),
        actionButton("up_scan", "Scan my sections for leftover LaTeX")
      ),
      helpText(
        "Pull refuses to run with uncommitted changes — commit first.",
        "Afterwards review with git diff, then commit (or git reset --hard to undo)."
      )
    ),
    log_box("log_up")
  )
)

# ---- server ------------------------------------------------------------------------------

server <- function(input, output, session) {
  tick <- reactiveVal(0) # bump after any change on disk
  refresh <- function() tick(tick() + 1)
  logs <- reactiveValues(conv = "", ad = "", my = "", up = "")
  # newest action on top; the steps of one action stay in order
  say <- function(which, ...) {
    txt <- paste(c(...), collapse = "\n")
    logs[[which]] <- paste0(
      format(Sys.time(), "[%H:%M:%S]\n"),
      txt,
      "\n\n",
      logs[[which]]
    )
  }

  # --- 1. convert ---
  observe({
    tick()
    chs <- tex_chapters()
    labels <- vapply(
      chs,
      function(ch) {
        n <- length(section_order(ch))
        if (n) sprintf("%s   (converted, %d sections)", ch, n) else ch
      },
      character(1)
    )
    updateSelectInput(
      session,
      "conv_ch",
      choices = setNames(chs, labels),
      selected = isolate(input$conv_ch) %||% chs[1]
    )
  })

  output$conv_sections <- renderTable({
    tick()
    req(input$conv_ch)
    ord <- section_order(input$conv_ch)
    validate(need(length(ord), "Not converted yet."))
    ad <- adopted_keys()
    keys <- paste0(input$conv_ch, "/", ord)
    data.frame(
      section = ord,
      heading = vapply(
        ord,
        function(l) {
          heading_of(p("qmd", ".sections", input$conv_ch, paste0(l, ".qmd")))
        },
        ""
      ),
      `my copy` = ifelse(keys %in% names(ad), ad[keys], ""),
      check.names = FALSE
    )
  })

  observeEvent(input$conv_go, {
    ch <- input$conv_ch
    req(ch)
    out <- character()
    withProgress(message = paste("Converting", ch), {
      if (isTRUE(input$conv_png)) {
        tex <- paste(
          readLines(p("tex", paste0(ch, ".tex")), warn = FALSE),
          collapse = "\n"
        )
        dirs <- unique(regmatches(tex, gregexpr("\\.\\./img/[^/}]+", tex))[[1]])
        for (d in sub("^\\.\\./", "", dirs)) {
          out <- c(
            out,
            run(paste(".qmd_translation/eps_to_png.sh", shQuote(d)))
          )
        }
      }
      out <- c(
        out,
        run(paste(".qmd_translation/rebuild_chapter.sh", shQuote(ch)))
      )
    })
    say("conv", out)
    refresh()
  })
  output$log_conv <- renderText(logs$conv)

  # --- 2. adopt ---
  observe({
    tick()
    chs <- Filter(function(ch) length(section_order(ch)) > 0, tex_chapters())
    updateSelectInput(
      session,
      "ad_ch",
      choices = chs,
      selected = isolate(input$ad_ch) %||% chs[1]
    )
    targets <- c("(don't add an include)" = "", chapter_qmds())
    updateSelectInput(
      session,
      "ad_into",
      choices = targets,
      selected = isolate(input$ad_into) %||% ""
    )
  })

  observe({
    tick()
    req(input$ad_ch)
    ord <- section_order(input$ad_ch)
    ad <- adopted_keys()
    labels <- vapply(
      ord,
      function(l) {
        h <- heading_of(p("qmd", ".sections", input$ad_ch, paste0(l, ".qmd")))
        k <- paste0(input$ad_ch, "/", l)
        paste0(
          l,
          " — ",
          h,
          if (k %in% names(ad)) paste0("   [adopted as ", ad[[k]], "]") else ""
        )
      },
      character(1)
    )
    updateSelectInput(session, "ad_sec", choices = setNames(ord, labels))
  })

  observeEvent(input$ad_sec, {
    req(input$ad_ch, input$ad_sec)
    updateTextInput(
      session,
      "ad_name",
      value = suggest_name(input$ad_ch, input$ad_sec)
    )
  })

  output$ad_preview <- renderText({
    req(input$ad_ch, input$ad_sec)
    f <- p("qmd", ".sections", input$ad_ch, paste0(input$ad_sec, ".qmd"))
    req(file.exists(f))
    x <- readLines(f, warn = FALSE)
    paste(substr(head(x[nzchar(x)], 8), 1, 160), collapse = "\n")
  })

  observeEvent(input$ad_go, {
    name <- trimws(input$ad_name)
    if (!valid_name(name)) {
      say(
        "ad",
        "Name may only contain letters, digits, _ and - (no spaces or .qmd)."
      )
      return()
    }
    out <- run(paste(
      ".qmd_translation/adopt.sh",
      shQuote(paste0(input$ad_ch, "/", input$ad_sec)),
      shQuote(name)
    ))
    if (
      nzchar(input$ad_into) &&
        file.exists(p("qmd", "_sections", paste0(name, ".qmd")))
    ) {
      f <- p("qmd", input$ad_into)
      cat(
        sprintf("\n{{< include _sections/%s.qmd >}}\n", name),
        file = f,
        append = TRUE
      )
      out <- c(
        out,
        sprintf(
          "added include line to qmd/%s (move it to where you want it)",
          input$ad_into
        )
      )
    }
    say("ad", out)
    refresh()
  })
  output$log_ad <- renderText(logs$ad)

  # --- 3. my sections ---
  observe({
    tick()
    s <- my_sections()
    files <- if (nrow(s)) s$file else character()
    updateSelectInput(
      session,
      "my_file",
      choices = files,
      selected = if (isTRUE(isolate(input$my_file) %in% files)) {
        isolate(input$my_file)
      } else {
        files[1]
      }
    )
  })
  observeEvent(
    input$my_file,
    updateTextInput(
      session,
      "my_newname",
      value = sub("\\.qmd$", "", input$my_file)
    )
  )
  output$my_table <- renderTable({
    tick()
    s <- my_sections()
    validate(need(nrow(s), "No sections adopted yet."))
    s
  })

  # replace (or with new = NULL, delete) include lines in every chapter file
  fix_includes <- function(old, new = NULL) {
    changed <- character()
    for (f in list.files(p("qmd"), pattern = "\\.qmd$", full.names = TRUE)) {
      x <- readLines(f, warn = FALSE)
      hit <- grepl(paste0("_sections/", old), x, fixed = TRUE)
      if (!any(hit)) {
        next
      }
      x <- if (is.null(new)) {
        x[!hit]
      } else {
        gsub(
          paste0("_sections/", old),
          paste0("_sections/", new),
          x,
          fixed = TRUE
        )
      }
      writeLines(x, f)
      changed <- c(changed, basename(f))
    }
    changed
  }

  observeEvent(input$my_rename, {
    old <- input$my_file
    req(old)
    new <- trimws(sub("\\.qmd$", "", input$my_newname))
    if (!valid_name(new)) {
      say("my", "Name may only contain letters, digits, _ and -.")
      return()
    }
    newf <- paste0(new, ".qmd")
    if (newf == old) {
      return()
    }
    if (file.exists(p("qmd", "_sections", newf))) {
      say("my", paste(newf, "already exists."))
      return()
    }
    tracked <- length(system2(
      "git",
      c(
        "-C",
        shQuote(root),
        "ls-files",
        "--",
        shQuote(file.path("qmd/_sections", old))
      ),
      stdout = TRUE
    )) >
      0
    cmd <- if (tracked) {
      paste(
        "git mv",
        shQuote(file.path("qmd/_sections", old)),
        shQuote(file.path("qmd/_sections", newf))
      )
    } else {
      paste(
        "mv",
        shQuote(file.path("qmd/_sections", old)),
        shQuote(file.path("qmd/_sections", newf))
      )
    }
    out <- run(cmd)
    ch <- fix_includes(old, newf)
    if (length(ch)) {
      out <- c(
        out,
        paste("updated include lines in:", paste(ch, collapse = ", "))
      )
    }
    say("my", out)
    refresh()
  })

  observeEvent(input$my_delete, {
    f <- input$my_file
    req(f)
    if (!isTRUE(input$my_confirm)) {
      say("my", "Tick the confirmation box first.")
      return()
    }
    tracked <- length(system2(
      "git",
      c(
        "-C",
        shQuote(root),
        "ls-files",
        "--",
        shQuote(file.path("qmd/_sections", f))
      ),
      stdout = TRUE
    )) >
      0
    out <- run(
      if (tracked) {
        paste("git rm -f", shQuote(file.path("qmd/_sections", f)))
      } else {
        paste("rm", shQuote(file.path("qmd/_sections", f)))
      }
    )
    ch <- fix_includes(f)
    if (length(ch)) {
      out <- c(
        out,
        paste("removed include lines from:", paste(ch, collapse = ", "))
      )
    }
    out <- c(
      out,
      paste0(
        "To get it back (if it was committed): git checkout HEAD -- qmd/_sections/",
        f
      )
    )
    say("my", out)
    updateCheckboxInput(session, "my_confirm", value = FALSE)
    refresh()
  })
  output$log_my <- renderText(logs$my)

  # --- 4. upstream & checks ---
  observeEvent(input$up_pull, {
    withProgress(
      message = "Pulling upstream",
      say("up", run(".qmd_translation/pull_upstream.sh"))
    )
    refresh()
  })
  observeEvent(input$up_status, say("up", run("git status --short")))
  observeEvent(
    input$up_terms,
    say(
      "up",
      run(
        ".qmd_translation/keyterms_missing.sh | grep . || echo 'Every key term in my sections has a definition in glossary.yml.'"
      )
    )
  )
  observeEvent(
    input$up_scan,
    say(
      "up",
      run(paste(
        "grep -n -o '\\\\[a-zA-Z]\\+' qmd/_sections/*.qmd | grep -v -E '\\\\(alpha|beta|theta|mu|sigma|sum|frac|leq|geq|neq|times|sim|mbox|text|mathrm|bar|hat|sqrt|left|right|begin|end|cdot|ldots|dots|infty|chi|pm|approx|lambda|rho|epsilon|delta|Delta|gamma|nu|omega|pi|tau|phi|psi|eta|kappa|xi|zeta|le|ge|ne|in|over|prod|int|log|exp|max|min|lim|binom|limits|quad|qquad|array|hline|displaystyle|underbrace|overline|boldsymbol|mathbf|mathcal|cdots|vdots|ddots|prime|cap|cup|mid)$'",
        "|| echo 'No leftover LaTeX commands found (math symbols are ignored).'"
      ))
    )
  )
  output$log_up <- renderText(logs$up)
}

shinyApp(ui, server)
