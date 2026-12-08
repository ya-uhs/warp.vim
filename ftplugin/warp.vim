" warp.vim - directory buffer local settings

if exists('b:did_warp_ftplugin')
  finish
endif
let b:did_warp_ftplugin = 1

call warp#setup_window()

nnoremap <buffer> <silent> <CR> :<C-u>call warp#enter()<CR>
nnoremap <buffer> <silent> - :<C-u>call warp#open_parent()<CR>
nnoremap <buffer> <silent> g. :<C-u>call warp#toggle_hidden()<CR>
nnoremap <buffer> <silent> gR :<C-u>call warp#toggle_recursive()<CR>

augroup warpBuffer
  autocmd! * <buffer>
  autocmd CursorMoved,CursorMovedI <buffer> call warp#guard_cursor()
  autocmd BufEnter <buffer> call warp#auto_refresh()
  autocmd BufWinEnter <buffer> call warp#setup_window()
augroup END

let b:undo_ftplugin = 'setlocal conceallevel< concealcursor< wrap<'
      \ . ' | silent! nunmap <buffer> <CR>'
      \ . ' | silent! nunmap <buffer> -'
      \ . ' | silent! nunmap <buffer> g.'
      \ . ' | silent! nunmap <buffer> gR'
      \ . ' | autocmd! warpBuffer * <buffer>'
