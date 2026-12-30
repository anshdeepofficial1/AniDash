<div class='grid grid-cols-1 gap-y-7 justify-center'>
  {#each [{name:'Your library',desc:'Watching, completed, planned, paused, dropped and favorites.',image:'library'},{name:'Offline downloads',desc:'Manage episodes saved for later viewing.',image:'downloads'}] as item}
  <div class='rounded-md bg-neutral-950 text-secondary-foreground flex w-full h-28 relative overflow-hidden border border-neutral-800'>
    <div class='w-40 sm:w-52 shrink-0 relative overflow-hidden'><img src={'/assets/screenshots/'+item.image+'.jpg'} alt={item.name} class='object-cover object-top h-full w-full' loading='lazy' /></div>
    <div class='flex-grow py-3 px-4 flex flex-col min-w-0'><div class='font-bold mb-2 text-sm'>{item.name}</div><div class='mb-2 h-0.5 w-full bg-blue-600'></div><div class='text-xs text-muted-foreground'>{item.desc}</div></div>
  </div>
  {/each}
</div>
