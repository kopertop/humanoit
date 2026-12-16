import {showAbout} from '../app/about.js'
import {projectStore} from '../app/project-catalog.js'
import {FILE_COMMANDS,createCommands,isBusy,snapshot} from './native-bridge.js'
import './native.css'

const INTERACTIVE='button,a,input,select,textarea,[role=button],[contenteditable],.pg-project-tab'
const rectOf=el=>{
  const r=el.getBoundingClientRect()
  return {x:r.left,y:r.top,width:r.width,height:r.height}
}

/**
 * Connects the editor to the Humanoit macOS app: menu commands, window state and
 * the draggable title-bar area. Does nothing outside the app.
 * @param {object} ctx editor context
 */
export function installNative(ctx){
  const handler=window.webkit?.messageHandlers?.humanoit
  if(!handler)return
  const post=message=>handler.postMessage(message)
  document.documentElement.classList.add('humanoit-native')

  const openExternal=async(token,name)=>{
    const response=await fetch('/__native/open/'+token,{cache:'no-store'})
    if(!response.ok)throw Error('Could not read '+name)
    return ctx.importAny(new File([await response.blob()],name))
  }
  const commands=createCommands(ctx,{doc:document,showAbout,openExternal})

  let last=''
  const sync=()=>{
    const state=snapshot(ctx,document,{projectFolderId:projectStore.id})
    const json=JSON.stringify(state)
    if(json!==last){last=json;post({type:'state',state})}
  }
  let queued=false
  const schedule=()=>{
    if(queued)return
    queued=true
    requestAnimationFrame(()=>{queued=false;sync();layout()})
  }

  // Empty parts of the project bar drag the window; its controls stay clickable.
  const bar=()=>document.querySelector('.topbar')
  let lastLayout=''
  const layout=()=>{
    const topbar=bar()
    const visible=topbar&&topbar.offsetParent!==null
    const value={type:'layout',region:visible?rectOf(topbar):null,
      blocks:visible?[...topbar.querySelectorAll(INTERACTIVE)].filter(el=>el.offsetParent!==null).map(rectOf):[]}
    const json=JSON.stringify(value)
    if(json!==lastLayout){lastLayout=json;post(value)}
  }

  window.humanoitNative={
    async run(name,arg){
      const command=commands[name]
      if(!command)throw Error('Unknown command '+name)
      if(FILE_COMMANDS.has(name)&&isBusy(ctx,document))return false
      try{
        const result=await command(arg)
        return result!==false
      }catch(error){
        ctx.notify(error.message,true)
        return false
      }finally{schedule()}
    },
    setInset(px){
      document.documentElement.style.setProperty('--native-inset',px+'px')
      schedule()
    }
  }

  for(const type of ['pointerup','keyup','input','change','focusin'])window.addEventListener(type,schedule,true)
  window.addEventListener('resize',schedule)
  new MutationObserver(schedule).observe(document.body,{subtree:true,childList:true,attributes:true,attributeFilter:['open','class','hidden']})
  setInterval(sync,1000)
  sync()
  layout()
  post({type:'ready',background:getComputedStyle(document.body).backgroundColor})
}
