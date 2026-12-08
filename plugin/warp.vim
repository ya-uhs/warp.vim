" warp.vim - edit the filesystem like a Vim buffer
" Maintainer: shu
" License: MIT

if exists('g:loaded_warp') || &compatible
  finish
endif
let g:loaded_warp = 1

command! -bang -nargs=? -complete=dir Warp
      \ call warp#open(empty(<q-args>) ? getcwd() : <q-args>, '', <bang>0)

nnoremap <silent> <Plug>(warp-up) :<C-u>call warp#open_parent()<CR>
if get(g:, 'warp_map_dash', 1) && maparg('-', 'n') ==# '' && !hasmapto('<Plug>(warp-up)', 'n')
  nmap - <Plug>(warp-up)
endif

augroup warp
  autocmd!
  " 'nested' so :edit calls issued while applying (buffer retargeting
  " after a rename/move) still fire autocmds.
  autocmd BufReadCmd warp://* nested call warp#read(expand('<amatch>'))
  autocmd BufWriteCmd warp://* nested call warp#write()
augroup END

if get(g:, 'warp_hijack', 1)
  " Take over directory buffers from netrw's FileExplorer.
  if exists('#FileExplorer')
    autocmd! FileExplorer *
  endif
  augroup warpHijack
    autocmd!
    autocmd VimEnter * if exists('#FileExplorer') | execute 'autocmd! FileExplorer *' | endif
    " 'nested' so that :edit warp://... inside the handler still fires
    " the warp BufReadCmd.
    autocmd BufEnter * nested call s:hijack(expand('<amatch>'))
  augroup END
endif

function! s:hijack(name) abort
  if a:name ==# '' || !isdirectory(a:name)
    return
  endif
  let bnr = bufnr('%')
  " Use the buffer's own name (not <amatch>, which resolves symlinks such
  " as /tmp -> /private/tmp on macOS) so the user's path is preserved.
  let dir = bufname(bnr)
  if dir ==# '' || !isdirectory(dir)
    return
  endif
  call warp#open(dir)
  if bufnr('%') != bnr && bufexists(bnr)
    execute 'silent! bwipeout' bnr
  endif
endfunction
