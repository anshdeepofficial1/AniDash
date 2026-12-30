import { afterEach, describe, expect, it, vi } from 'vitest';
import { PublicAnimeMetadataProvider } from '../src/providers';

const json=(body:unknown,status=200)=>new Response(JSON.stringify(body),{status});
const kitsu={id:'12',attributes:{canonicalTitle:'One Piece',subtype:'TV',status:'current'}};
const zip={titles:{en:'One Piece'},mappings:{anilist_id:21,mal_id:21,kitsu_id:12,type:'TV'},episodeCount:1180,episodes:{'608':{title:{en:'Episode'},airDateUtc:'2013-01-01T00:00:00Z'}}};
const provider=()=>new PublicAnimeMetadataProvider({REQUEST_TIMEOUT_MS:'2000'} as any);
afterEach(()=>vi.unstubAllGlobals());
describe('provider fallbacks and truthful coverage',()=>{
  it('uses Kitsu search and links only verified cross-provider IDs when AniList refuses access',async()=>{
    vi.stubGlobal('fetch',vi.fn(async(url:string)=>{
      if(url.includes('graphql.anilist'))return json({},403);
      if(url.includes('api.jikan'))return json({},503);
      if(url.includes('api.ani.zip'))return json(zip);
      return json({data:[kitsu]});
    }));
    const result=await provider().searchAnime('One Piece',2);
    expect(result).toMatchObject({ok:true,source:'kitsu',data:[{anilist_id:21,mal_id:21,title:'One Piece'}]});
  });
  it('falls back to exact Ani-Zip details and reports verified Kitsu relation coverage',async()=>{
    vi.stubGlobal('fetch',vi.fn(async(url:string)=>{
      if(url.includes('graphql.anilist'))return json({},403);
      if(url.includes('api.ani.zip'))return json(zip);
      if(url.includes('media-relationships'))return json({data:[{attributes:{role:'sequel'},relationships:{destination:{data:{type:'anime',id:'13'}}}}],included:[{id:'13',type:'anime',attributes:{canonicalTitle:'Related anime',subtype:'TV'}}]});
      return json({data:kitsu});
    }));
    const result=await provider().getAnimeDetails(21);
    expect(result).toMatchObject({ok:true,source:'ani_zip+kitsu',data:{anilist_id:21,mal_id:21,episodes:1180,relations_verified:true,relations:[{relation_type:'SEQUEL',anilist_id:null,kitsu_id:13}]}});
  });
  it('returns exact episode metadata without inventing filler status if Jikan fails',async()=>{
    vi.stubGlobal('fetch',vi.fn(async(url:string)=>url.includes('api.ani.zip')?json(zip):json({},503)));
    expect(await provider().getEpisodes(null,21)).toEqual([expect.objectContaining({episode_number:608,is_filler:null})]);
  });
  it('matches FillerLists by external ID and title, and supplies a bounded story arc',async()=>{
    const extended={...zip,mappings:{...zip.mappings,thetvdb_id:81797}};
    vi.stubGlobal('fetch',vi.fn(async(url:string)=>{
      if(url.includes('api.ani.zip'))return json(extended);
      if(url.includes('/api/v1/shows'))return json({shows:[{show:'one-piece',name:'One Piece',ids:{tvdb:81797}}]});
      if(url.includes('fillerlists.com/data/'))return json({show:'one-piece',ids:{tvdb:81797},episodes:[{n:608,type:'mixed',arc:'Sample arc'},{n:609,type:'filler',arc:'Sample arc'}]});
      return json({},503);
    }));
    const p=provider();
    expect(await p.getEpisodes(null,21)).toEqual([expect.objectContaining({episode_number:608,is_filler:false,is_mixed:true,classification_source:expect.stringContaining('CC BY-SA')}),expect.objectContaining({episode_number:609,is_filler:true})]);
    expect(await p.getArcs(21)).toEqual([{title:'Sample arc',start_episode:608,end_episode:609}]);
  });
  it('labels the schedule fallback partial and verifies exact episode dates',async()=>{
    const airing_at=new Date(Date.now()+3600000).toISOString();
    vi.stubGlobal('fetch',vi.fn(async(url:string)=>{
      if(url.includes('graphql.anilist'))return json({},403);
      if(url.includes('api.ani.zip'))return json({...zip,episodes:{'608':{airDateUtc:airing_at}}});
      return json({data:[kitsu]});
    }));
    expect(await provider().getReleaseSchedule('today')).toEqual([expect.objectContaining({episode:608,airing_at,coverage:'partial'})]);
  });
  it('aborts every timed-out upstream request instead of waiting sequentially',async()=>{
    vi.stubGlobal('fetch',vi.fn(async(_url:string,opts:RequestInit)=>new Promise<Response>((_,reject)=>opts.signal?.addEventListener('abort',()=>reject(new Error('aborted'))))));
    const start=Date.now();
    const result=await provider().searchAnime('test',2);
    expect(result).toMatchObject({ok:false,error_code:'metadata_upstream_error'});
    expect(Date.now()-start).toBeLessThan(1500);
  });
});
