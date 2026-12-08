" warp.vim - core implementation

" Session-wide entry registry. Every listed file/dir gets a numeric id;
" the id is embedded (concealed) at the start of each buffer line so that
" renames, copies and deletes can be told apart reliably even after
" arbitrary text edits (:%s, visual block, dd/p across buffers, ...).
let s:entries = {}   " id -> {'path': ..., 'isdir': ...}
let s:next_id = 1

" ---------------------------------------------------------------- helpers

function! s:error(msg) abort
  echohl ErrorMsg
  echomsg 'warp: ' . a:msg
  echohl None
endfunction

function! s:exists(path) abort
  return getftype(a:path) !=# ''
endfunction

function! s:norm(path) abort
  let p = fnamemodify(a:path, ':p')
  if p !=# '/'
    let p = substitute(p, '/\+$', '', '')
  endif
  return p
endfunction

function! s:parent(path) abort
  return a:path ==# '/' ? '/' : fnamemodify(a:path, ':h')
endfunction

function! s:join(dir, name) abort
  return (a:dir ==# '/' ? '/' : a:dir . '/') . a:name
endfunction

" Recursive (flat) buffers get a trailing '**': warp:///path/to/dir/**
function! s:bufname(dir, ...) abort
  return 'warp://' . (a:dir ==# '/' ? '/' : a:dir . '/')
        \ . (a:0 && a:1 ? '**' : '')
endfunction

function! s:name_is_recursive(name) abort
  return a:name =~# '\*\*$'
endfunction

function! s:dir_from_bufname(name) abort
  return s:norm(substitute(substitute(a:name, '^warp://', '', ''), '\*\*$', '', ''))
endfunction

" Path of {path} relative to {root}, or '' when it is not under {root}.
function! s:relpath(root, path) abort
  let pre = a:root ==# '/' ? '/' : a:root . '/'
  return stridx(a:path, pre) == 0 ? strpart(a:path, len(pre)) : ''
endfunction

function! s:mkparent(path) abort
  let p = s:parent(a:path)
  if isdirectory(p)
    return 1
  endif
  try
    call mkdir(p, 'p')
  catch
  endtry
  return isdirectory(p)
endfunction

function! s:confirm(msg, default) abort
  if !get(g:, 'warp_confirm', 1)
    return 1
  endif
  try
    return confirm(a:msg, "&Yes\n&No", a:default) == 1
  catch
    return 0
  endtry
endfunction

" Always interactive: never recursively delete without an explicit answer.
function! s:confirm_recursive(msg) abort
  try
    return confirm(a:msg, "&Yes\n&No", 2) == 1
  catch
    return 0
  endtry
endfunction

" Name shown on a line, id prefix stripped, '' for ../ and blanks.
function! s:name_on_line(line) abort
  if a:line =~# '^\s*$' || a:line =~# '^\.\./\=$'
    return ''
  endif
  return substitute(a:line, '^/\d\+ ', '', '')
endfunction

" ------------------------------------------------------------- navigation

" warp#open({dir} [, {focus} [, {recursive}]])
" {recursive} defaults to the current warp buffer's mode when called from
" one (so - and <CR> stay in the flat view), otherwise 0.
function! warp#open(dir, ...) abort
  let dir = s:norm(a:dir)
  if !isdirectory(dir)
    call s:error('not a directory: ' . dir)
    return
  endif
  let recursive = a:0 >= 2 ? a:2
        \ : (&filetype ==# 'warp' && get(b:, 'warp_recursive', 0))
  let target = s:bufname(dir, recursive)
  if bufname('%') ==# target
    if !&modified
      call warp#refresh()
    endif
  else
    execute 'edit' fnameescape(target)
  endif
  if a:0 && a:1 !=# ''
    call s:focus(substitute(a:1, '/$', '', ''))
  endif
endfunction

function! warp#open_parent() abort
  if &filetype ==# 'warp'
    let cur = get(b:, 'warp_dir', '')
    if cur ==# '' || cur ==# '/'
      return
    endif
    call warp#open(s:parent(cur), fnamemodify(cur, ':t'))
  else
    let file = expand('%:p')
    if file ==# ''
      call warp#open(getcwd())
    elseif isdirectory(file)
      call warp#open(s:parent(s:norm(file)), fnamemodify(s:norm(file), ':t'))
    else
      call warp#open(fnamemodify(file, ':h'), fnamemodify(file, ':t'))
    endif
  endif
endfunction

function! warp#enter() abort
  let line = getline('.')
  if line =~# '^\.\./\=$'
    call warp#open_parent()
    return
  endif
  let name = s:name_on_line(line)
  if name ==# ''
    return
  endif
  let path = s:join(b:warp_dir, substitute(name, '/\+$', '', ''))
  if name =~# '/$' || isdirectory(path)
    call warp#open(path)
  else
    execute 'edit' fnameescape(path)
  endif
endfunction

function! s:focus(name) abort
  let pre = '\V\^\%(/\d\+ \)\=' . escape(a:name, '\')
  call cursor(1, 1)
  let lnum = search(pre . '/\=\$', 'cW')
  if lnum == 0 && get(b:, 'warp_recursive', 0)
    " Flat view lists a directory's contents, not the directory itself.
    let lnum = search(pre . '/', 'cW')
  endif
  if lnum > 0
    call warp#guard_cursor()
  endif
  return lnum > 0
endfunction

" Keep the cursor off the concealed id prefix.
function! warp#guard_cursor() abort
  let e = matchend(getline('.'), '^/\d\+ ')
  if e > 0 && col('.') <= e
    call cursor(line('.'), e + 1)
  endif
endfunction

" -------------------------------------------------------------- rendering

function! warp#read(name) abort
  let dir = s:dir_from_bufname(a:name)
  let b:warp_dir = dir
  let b:warp_recursive = s:name_is_recursive(a:name)
  setlocal buftype=acwrite bufhidden=hide noswapfile nobuflisted noundofile
  call s:render(dir)
  setlocal filetype=warp
endfunction

function! warp#refresh() abort
  if get(b:, 'warp_dir', '') ==# ''
    return
  endif
  let pos = getpos('.')
  let name = s:name_on_line(getline('.'))
  call s:render(b:warp_dir)
  if name ==# '' || !s:focus(substitute(name, '/\+$', '', ''))
    call setpos('.', pos)
    call warp#guard_cursor()
  endif
endfunction

function! warp#auto_refresh() abort
  if &filetype ==# 'warp' && !&modified
    call warp#refresh()
  endif
endfunction

function! warp#setup_window() abort
  setlocal conceallevel=2 concealcursor=nvic nowrap
endfunction

function! s:names(dir) abort
  if exists('*readdir')
    return readdir(a:dir)
  endif
  let pre = (a:dir ==# '/' ? '/' : a:dir . '/')
  let out = []
  for f in glob(pre . '*', 1, 1) + glob(pre . '.*', 1, 1)
    let t = fnamemodify(f, ':t')
    if t !=# '.' && t !=# '..'
      call add(out, t)
    endif
  endfor
  return out
endfunction

function! s:cmp(a, b) abort
  if a:a.isdir != a:b.isdir
    return a:a.isdir ? -1 : 1
  endif
  return a:a.name ==? a:b.name ? 0 : (a:a.name <? a:b.name ? -1 : 1)
endfunction

function! s:list(dir) abort
  let show_hidden = get(b:, 'warp_show_hidden', get(g:, 'warp_show_hidden', 0))
  if get(b:, 'warp_recursive', 0)
    let out = []
    let s:list_truncated = 0
    call s:walk(a:dir, '', show_hidden, out)
    if s:list_truncated
      call s:error('flat view truncated at ' . len(out)
            \ . ' entries (g:warp_flat_limit); unlisted files are left alone')
    endif
    return out
  endif
  let out = []
  for name in s:names(a:dir)
    if !show_hidden && name =~# '^\.'
      continue
    endif
    call add(out, {'name': name, 'isdir': isdirectory(s:join(a:dir, name))})
  endfor
  return sort(out, function('s:cmp'))
endfunction

" Flat recursive listing: every file as a path relative to the root, a
" directory's own files before its subdirectories.  Directories appear as
" lines ("dir/") only when empty, or when they are symlinks (not followed).
function! s:walk(abs, rel, show_hidden, out) abort
  let limit = get(g:, 'warp_flat_limit', 2000)
  let files = []
  let dirs = []
  for name in s:names(a:abs)
    if !a:show_hidden && name =~# '^\.'
      continue
    endif
    let path = s:join(a:abs, name)
    if isdirectory(path) && getftype(path) !=# 'link'
      call add(dirs, name)
    else
      call add(files, {'name': a:rel . name, 'isdir': isdirectory(path)})
    endif
  endfor
  for f in sort(files, function('s:cmp'))
    if len(a:out) >= limit
      let s:list_truncated = 1
      return
    endif
    call add(a:out, f)
  endfor
  for d in sort(dirs, 'i')
    let before = len(a:out)
    call s:walk(s:join(a:abs, d), a:rel . d . '/', a:show_hidden, a:out)
    if s:list_truncated
      return
    endif
    if len(a:out) == before
      if len(a:out) >= limit
        let s:list_truncated = 1
        return
      endif
      call add(a:out, {'name': a:rel . d, 'isdir': 1})
    endif
  endfor
endfunction

" Switch the current warp buffer between the normal and the flat view,
" keeping the cursor on the same entry.
function! warp#toggle_recursive() abort
  if &filetype !=# 'warp'
    return
  endif
  if &modified
    call s:error('buffer has unsaved changes; :w or :e! before switching views')
    return
  endif
  let dir = b:warp_dir
  let name = substitute(s:name_on_line(getline('.')), '/\+$', '', '')
  let recursive = !get(b:, 'warp_recursive', 0)
  if !recursive
    " Leaving the flat view: focus the top-level entry containing it.
    let name = matchstr(name, '^[^/]*')
  endif
  call warp#open(dir, name, recursive)
endfunction

function! warp#toggle_hidden() abort
  if &filetype !=# 'warp'
    return
  endif
  if &modified
    call s:error('buffer has unsaved changes; :w or :e! before toggling hidden files')
    return
  endif
  let b:warp_show_hidden = !get(b:, 'warp_show_hidden', get(g:, 'warp_show_hidden', 0))
  call warp#refresh()
endfunction

function! s:render(dir) abort
  if !isdirectory(a:dir)
    call s:error('directory no longer exists: ' . a:dir)
    return
  endif
  let items = s:list(a:dir)
  " Allocate ids first so every line gets the same (uniform) prefix width;
  " uniform width keeps visual-block columns aligned under conceal.
  let snapshot = {}
  let ids = []
  for item in items
    let id = s:next_id
    let s:next_id += 1
    let s:entries[id] = {'path': s:join(a:dir, item.name), 'isdir': item.isdir}
    let snapshot[id] = item.name
    call add(ids, id)
  endfor
  let width = max([3, len(string(s:next_id - 1))])
  let lines = []
  if a:dir !=# '/'
    call add(lines, '../')
  endif
  for i in range(len(items))
    call add(lines, printf('/%0' . width . 'd %s%s',
          \ ids[i], items[i].name, items[i].isdir ? '/' : ''))
  endfor
  let b:warp_snapshot = snapshot
  " Suppress undo for the render itself: 'u' should never restore a stale
  " listing, only the user's own edits since the last render.
  let ul = &l:undolevels
  setlocal undolevels=-1 modifiable
  silent keepjumps %delete _
  if !empty(lines)
    call setline(1, lines)
  endif
  execute 'setlocal undolevels=' . ul
  setlocal nomodified
endfunction

" ----------------------------------------------------- cross-buffer state

function! s:buf_has_id(bnr, id) abort
  let pat = '^/0*' . a:id . ' '
  for line in getbufline(a:bnr, 1, '$')
    if line =~# pat
      return 1
    endif
  endfor
  return 0
endfunction

" A pasted entry becomes a move (not a copy) when its line was deleted in
" the source directory's warp buffer - either still unsaved there, or
" already recorded as a pending move by a save of that buffer.
" Ids are unique per render, so the buffer whose snapshot holds the id is
" the source buffer (normal or flat view alike).
function! s:move_source(id, src) abort
  for bnr in range(1, bufnr('$'))
    if bnr == bufnr('%') || !bufloaded(bnr)
      continue
    endif
    if getbufvar(bnr, '&filetype') !=# 'warp'
      continue
    endif
    if has_key(getbufvar(bnr, 'warp_pending_moves', {}), a:id)
      return bnr
    endif
    if getbufvar(bnr, '&modified')
          \ && has_key(getbufvar(bnr, 'warp_snapshot', {}), a:id)
          \ && !s:buf_has_id(bnr, a:id)
      return bnr
    endif
  endfor
  return 0
endfunction

" True if the id's line lives in another (unsaved) warp buffer, meaning a
" move is pending there and this buffer must not delete the entry.
function! s:pasted_elsewhere(id) abort
  for bnr in range(1, bufnr('$'))
    if bnr == bufnr('%') || !bufloaded(bnr)
      continue
    endif
    if getbufvar(bnr, '&filetype') ==# 'warp' && getbufvar(bnr, '&modified')
          \ && s:buf_has_id(bnr, a:id)
      return bnr
    endif
  endfor
  return 0
endfunction

" Propagate a successful rename/move of {old} -> {new} (file or directory)
" to everything that still refers to {old}: the entry registry, loaded
" file buffers (so :w in them cannot resurrect the old name), and warp
" buffers viewing a renamed directory.
function! s:retarget(old, new) abort
  for e in values(s:entries)
    if e.path ==# a:old
      let e.path = a:new
    elseif stridx(e.path, a:old . '/') == 0
      let e.path = a:new . strpart(e.path, len(a:old))
    endif
  endfor

  for bnr in range(1, bufnr('$'))
    if !bufloaded(bnr) || bufname(bnr) ==# ''
          \ || getbufvar(bnr, '&buftype') !=# ''
      continue
    endif
    let p = fnamemodify(bufname(bnr), ':p')
    if p ==# a:old
      let newpath = a:new
    elseif stridx(p, a:old . '/') == 0
      let newpath = a:new . strpart(p, len(a:old))
    else
      continue
    endif
    if getbufvar(bnr, '&modified')
      call s:error('buffer with unsaved changes was renamed on disk: '
            \ . bufname(bnr) . ' -> ' . newpath . ' (use :saveas)')
      continue
    endif
    " Never enter the old buffer: its file is gone, and entering it raises
    " E211.  Build a buffer for the new path on the side, point any windows
    " at it, and wipe the stale one.
    if exists('*bufadd')
      let newb = bufadd(newpath)
      call bufload(newb)
      call setbufvar(newb, '&buflisted', getbufvar(bnr, '&buflisted'))
      for w in win_findbuf(bnr)
        call win_execute(w, 'let w:warp_view = winsaveview()')
        call win_execute(w, 'silent keepalt buffer ' . newb)
        call win_execute(w, 'call winrestview(w:warp_view) | unlet w:warp_view')
      endfor
    endif
    if bufexists(bnr) && bnr != bufnr('%') && empty(win_findbuf(bnr))
      execute 'silent! bwipeout' bnr
    endif
  endfor

  for bnr in range(1, bufnr('$'))
    if !bufloaded(bnr) || bnr == bufnr('%')
          \ || getbufvar(bnr, '&filetype') !=# 'warp'
      continue
    endif
    let wd = getbufvar(bnr, 'warp_dir', '')
    if wd ==# a:old
      let newdir = a:new
    elseif stridx(wd, a:old . '/') == 0
      let newdir = a:new . strpart(wd, len(a:old))
    else
      continue
    endif
    if getbufvar(bnr, '&modified')
      call s:error('warp buffer for renamed directory has unsaved changes: ' . wd)
      continue
    endif
    for w in win_findbuf(bnr)
      call win_execute(w, 'silent keepalt edit ' . fnameescape(
            \ s:bufname(newdir, getbufvar(bnr, 'warp_recursive', 0))))
    endfor
    if bufexists(bnr) && empty(win_findbuf(bnr))
      execute 'silent! bwipeout' bnr
    endif
  endfor
endfunction

" ------------------------------------------------------------ apply (:w)

function! warp#write() abort
  let afile = expand('<afile>')
  if afile !=# '' && afile !=# bufname('%')
    call s:error(':w <path> is not supported in a warp buffer')
    return
  endif
  let dir = get(b:, 'warp_dir', '')
  if dir ==# ''
    return
  endif
  let recursive = get(b:, 'warp_recursive', 0)

  " ---- parse the buffer
  let parse_errs = []
  let parsed = []
  let names_seen = {}
  for lnum in range(1, line('$'))
    let line = getline(lnum)
    if line =~# '^\s*$' || line =~# '^\.\./\=$'
      continue
    endif
    let id = 0
    let rest = line
    let m = matchlist(line, '^/\(\d\+\) \(.*\)$')
    if !empty(m)
      let id = str2nr(m[1])
      let rest = m[2]
    endif
    let isdir = rest =~# '/$'
    let name = substitute(rest, '/\+$', '', '')
    if recursive
      " Relative paths: no empty, '.' or '..' components, no leading '/'.
      let bad = name ==# '' || name =~# '^/' || name =~# '//'
            \ || name =~# '\%(^\|/\)\.\.\=\%(/\|$\)'
    else
      let bad = name ==# '' || name =~# '/' || name ==# '.' || name ==# '..'
    endif
    if bad
      call add(parse_errs, 'line ' . lnum . ': invalid name: ' . string(line)
            \ . (!recursive && name =~# '/' ? ' (paths need the flat view, :Warp!)' : ''))
      continue
    endif
    if has_key(names_seen, name)
      call add(parse_errs, 'line ' . lnum . ': duplicate name: ' . name)
      continue
    endif
    let names_seen[name] = 1
    call add(parsed, {'id': id, 'name': name, 'isdir': isdir})
  endfor
  if !empty(parse_errs)
    for e in parse_errs
      call s:error(e)
    endfor
    call s:error('nothing was applied; fix the buffer and :w again')
    return
  endif

  " ---- diff against the registry / snapshot
  let groups = {}
  for p in parsed
    if p.id != 0 && !has_key(s:entries, p.id)
      let p.id = 0   " stale id (typed by hand?) -> treat as create
    endif
    if p.id != 0
      if !has_key(groups, p.id)
        let groups[p.id] = []
      endif
      call add(groups[p.id], p)
    endif
  endfor

  let ops = {'deletes': [], 'moves': [], 'renames': [], 'copies': [],
        \ 'creates': []}
  let notes = []
  for p in parsed
    if p.id == 0
      call add(ops.creates, {'name': p.name, 'isdir': p.isdir})
    endif
  endfor
  let snapshot = get(b:, 'warp_snapshot', {})
  for [id, plist] in items(groups)
    let entry = s:entries[id]
    let src = entry.path
    " An entry listed by this buffer's last render: edits are renames and
    " duplicates.  Anything else was pasted in (from another buffer, or
    " yanked before an earlier :w) and becomes a move or a copy.
    let local = has_key(snapshot, id)
    if local
      let origname = snapshot[id]
      let keep = -1
      for i in range(len(plist))
        if plist[i].name ==# origname
          let keep = i
          break
        endif
      endfor
      if keep < 0
        " Original name is gone from this dir: first occurrence is a rename.
        call add(ops.renames, {'id': id, 'src': src,
              \ 'dst': s:join(dir, plist[0].name)})
      endif
      for i in range(len(plist))
        if i != keep && !(keep < 0 && i == 0)
          call add(ops.copies, {'src': src, 'dst': s:join(dir, plist[i].name)})
        endif
      endfor
    else
      " Cross-directory: a move if the source line was deleted (unsaved)
      " in the source directory's warp buffer, otherwise a copy.
      let move_bnr = s:move_source(id, src)
      let first_dst = s:join(dir, plist[0].name)
      if move_bnr
        call add(ops.moves, {'id': id, 'src': src, 'dst': first_dst,
              \ 'bnr': move_bnr})
      endif
      for i in range(len(plist))
        if move_bnr && i == 0
          continue
        endif
        " After a move, extra occurrences copy from the moved location.
        call add(ops.copies, {'src': move_bnr ? first_dst : src,
              \ 'dst': s:join(dir, plist[i].name)})
      endfor
    endif
  endfor
  for [id, name] in items(snapshot)
    if !has_key(groups, id)
      let entry = get(s:entries, id, {})
      if empty(entry) || !s:exists(entry.path)
        continue
      endif
      let pending = s:pasted_elsewhere(id)
      if pending
        " Defer to the buffer holding the pasted line: remember the intent
        " so its save performs a move even after this buffer is saved.
        let b:warp_pending_moves = get(b:, 'warp_pending_moves', {})
        let b:warp_pending_moves[id] = 1
        call add(notes, name . ' is pasted in ' . bufname(pending)
              \ . '; save that buffer to complete the move')
        continue
      endif
      call add(ops.deletes, {'id': id, 'path': entry.path})
    endif
  endfor

  let total = len(ops.deletes) + len(ops.moves) + len(ops.renames)
        \ + len(ops.copies) + len(ops.creates)
  if total == 0
    if empty(notes)
      setlocal nomodified
      echo 'warp: no changes'
    else
      " Keep the buffer modified: the remaining diff (the deleted line) is
      " deliberately unapplied until the pending move completes.
      for n in notes
        echomsg 'warp: ' . n
      endfor
    endif
    return
  endif

  " ---- confirm
  let msg = ['warp.vim will apply ' . total . ' operation(s):']
  for op in ops.deletes
    call add(msg, '  delete ' . op.path)
  endfor
  for op in ops.moves
    call add(msg, '  move   ' . op.src . ' -> ' . op.dst)
  endfor
  for op in ops.renames
    call add(msg, '  rename ' . op.src . ' -> ' . op.dst)
  endfor
  for op in ops.copies
    call add(msg, '  copy   ' . op.src . ' -> ' . op.dst)
  endfor
  for op in ops.creates
    call add(msg, '  create ' . s:join(dir, op.name) . (op.isdir ? '/' : ''))
  endfor
  if !s:confirm(join(msg, "\n") . "\nProceed?", 1)
    echo 'warp: aborted (buffer left unsaved)'
    return
  endif

  let errs = s:apply(ops, dir)
  if recursive
    call s:prune_emptied(ops, dir)
  endif
  let pos = getpos('.')
  call s:render(dir)
  call setpos('.', pos)
  call warp#guard_cursor()
  for n in notes
    echomsg 'warp: ' . n
  endfor
  if empty(errs)
    echo 'warp: applied ' . total . ' operation(s)'
  else
    for e in errs
      call s:error(e)
    endfor
  endif
endfunction

function! s:apply(ops, dir) abort
  let errs = []

  " Deletes first so their names become available to renames/copies.
  for op in a:ops.deletes
    let t = getftype(op.path)
    if t ==# ''
      continue
    elseif t ==# 'dir'
      if delete(op.path, 'd') != 0
        if s:confirm_recursive('Directory not empty: ' . op.path
              \ . "\nDelete recursively?")
          if delete(op.path, 'rf') != 0
            call add(errs, 'failed to delete ' . op.path)
            continue
          endif
        else
          call add(errs, 'skipped delete of non-empty directory ' . op.path)
          continue
        endif
      endif
    elseif delete(op.path) != 0
      call add(errs, 'failed to delete ' . op.path)
      continue
    endif
    if has_key(s:entries, op.id)
      call remove(s:entries, op.id)
    endif
  endfor

  " Renames are two-phase (src -> tmp, tmp -> dst) so swaps like a<->b work.
  let staged = []
  for op in a:ops.renames
    let tmp = op.src . '.warp-tmp'
    while s:exists(tmp)
      let tmp .= 'x'
    endwhile
    if rename(op.src, tmp) != 0
      call add(errs, 'failed to rename ' . op.src)
    else
      call add(staged, [op, tmp])
    endif
  endfor
  let tmpmap = {}
  for [op, tmp] in staged
    let tmpmap[op.src] = tmp
  endfor

  " Moves (cross-directory renames) run after phase 1 so a name freed by
  " an in-dir rename can be taken by an incoming file.
  for op in a:ops.moves
    if s:exists(op.dst)
      call add(errs, 'exists, not overwriting: ' . op.dst)
    elseif !s:mkparent(op.dst)
      call add(errs, 'failed to create directory for ' . op.dst)
    elseif rename(op.src, op.dst) != 0
      call add(errs, 'failed to move ' . op.src . ' -> ' . op.dst)
    else
      " The source buffer's pending dd must not turn into a delete later.
      let snap = getbufvar(op.bnr, 'warp_snapshot', {})
      if has_key(snap, op.id)
        call remove(snap, op.id)
      endif
      let pend = getbufvar(op.bnr, 'warp_pending_moves', {})
      if has_key(pend, op.id)
        call remove(pend, op.id)
      endif
      call s:retarget(op.src, op.dst)
    endif
  endfor

  " Copies run between the two phases: sources that are being renamed in
  " the same batch are read from their tmp location.
  for op in a:ops.copies
    let src = get(tmpmap, op.src, op.src)
    if s:exists(op.dst)
      call add(errs, 'exists, not overwriting: ' . op.dst)
    elseif !s:exists(src)
      call add(errs, 'copy source missing: ' . op.src)
    elseif !s:mkparent(op.dst)
      call add(errs, 'failed to create directory for ' . op.dst)
    else
      let e = s:copy(src, op.dst)
      if e !=# ''
        call add(errs, e)
      endif
    endif
  endfor

  for [op, tmp] in staged
    if s:exists(op.dst)
      call rename(tmp, op.src)
      call add(errs, 'exists, not overwriting: ' . op.dst)
    elseif !s:mkparent(op.dst)
      call rename(tmp, op.src)
      call add(errs, 'failed to create directory for ' . op.dst)
    elseif rename(tmp, op.dst) != 0
      call rename(tmp, op.src)
      call add(errs, 'failed to rename ' . op.src . ' -> ' . op.dst)
    else
      " Updates the registry and any open buffers on the old path.
      call s:retarget(op.src, op.dst)
    endif
  endfor

  for op in a:ops.creates
    let path = s:join(a:dir, op.name)
    if s:exists(path)
      call add(errs, 'exists: ' . path)
    elseif !s:mkparent(path)
      call add(errs, 'failed to create directory for ' . path)
    elseif op.isdir
      try
        call mkdir(path)
      catch
        call add(errs, 'failed to create directory ' . path)
      endtry
    elseif writefile([], path, 'b') != 0
      call add(errs, 'failed to create ' . path)
    endif
  endfor

  return errs
endfunction

" Flat view only: directories left empty because everything in them was
" moved, renamed or deleted away are removed (never the root itself, and
" delete(, 'd') refuses anything still holding files, hidden ones included).
function! s:prune_emptied(ops, root) abort
  let cands = {}
  for op in a:ops.moves + a:ops.renames
    let cands[s:parent(op.src)] = 1
  endfor
  for op in a:ops.deletes
    let cands[s:parent(op.path)] = 1
  endfor
  for d in sort(keys(cands), {a, b -> len(b) - len(a)})
    while s:relpath(a:root, d) !=# '' && isdirectory(d)
          \ && empty(s:names(d)) && delete(d, 'd') == 0
      let d = s:parent(d)
    endwhile
  endfor
endfunction

function! s:copy(src, dst) abort
  if isdirectory(a:src)
    try
      call mkdir(a:dst)
    catch
      return 'failed to create directory ' . a:dst
    endtry
    for name in s:names(a:src)
      let e = s:copy(a:src . '/' . name, a:dst . '/' . name)
      if e !=# ''
        return e
      endif
    endfor
    return ''
  endif
  try
    call writefile(readfile(a:src, 'b'), a:dst, 'b')
  catch
    return 'failed to copy ' . a:src . ' -> ' . a:dst
  endtry
  let perm = getfperm(a:src)
  if perm !=# ''
    call setfperm(a:dst, perm)
  endif
  return ''
endfunction
