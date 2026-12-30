import { EpisodeInfoItem } from './spoiler';
import { Env } from './types';


export interface AnimeSummary {
  anilist_id: number | null;
  mal_id: number | null;
  title: string;
  english_title: string | null;
  native_title: string | null;
  format: string | null;
  status: string | null;
  episodes: number | null;
  average_score: number | null;
  genres: string[];
  description: string | null;
  cover_image: string | null;
  next_airing_episode: { episode: number; airing_at: string } | null;
  relations_verified?: boolean;
  relations_partial?: boolean;
  relations: Array<{
    relation_type: string;
    anilist_id: number | null;
    kitsu_id?: number;
    title: string;
    format: string | null;
    episodes: number | null;
  }>;
  recommendations: Array<{
    anilist_id: number;
    title: string;
    format: string | null;
    average_score: number | null;
  }>;
}

export type MetadataResult<T> =
  | { ok: true; data: T; source: string }
  | { ok: false; error_code: 'metadata_upstream_error' | 'not_found'; message: string; upstream_errors: string[] };

export interface MetadataProvider {
  searchAnime(query: string, limit: number): Promise<MetadataResult<AnimeSummary[]>>;
  getAnimeDetails(anilistId: number): Promise<MetadataResult<AnimeSummary>>;
  getEpisodes(malId: number | null, anilistId: number | null): Promise<EpisodeInfoItem[] | null>;
  getArcs?(anilistId:number):Promise<Array<{title:string;start_episode:number;end_episode:number}>|null>;
  getReleaseSchedule(day?: string): Promise<ScheduleItem[] | null>;
}

type ScheduleItem = { anilist_id:number;title:string;episode:number;airing_at:string;source?:string;coverage?:'partial' };
interface ZipData {
  titles?:Record<string,string>;
  mappings?:{anilist_id?:number;mal_id?:number;kitsu_id?:number;type?:string;thetvdb_id?:number};
  episodeCount?:number;
  images?:Array<{coverType?:string;url?:string}>;
  episodes?:Record<string,{title?:{en?:string};summary?:string;image?:string;airDateUtc?:string}>;
}
interface KitsuEntry {
 id?:string;
 attributes?: {canonicalTitle?:string;titles?:{en?:string;ja_jp?:string};subtype?:string;status?:string;episodeCount?:number;averageRating?:string;synopsis?:string;posterImage?:{large?:string;medium?:string}};
}
const ANIDASH_UA = 'AniDash-AI-Connect/2.0 (+https://anidashweb.vercel.app)';

const ANILIST_SEARCH_QUERY = `
query ($search: String, $perPage: Int) {
  Page(perPage: $perPage) {
    media(search: $search, type: ANIME, isAdult: false) {
      id idMal format status episodes averageScore genres description(asHtml: false)
      title { romaji english native }
      coverImage { large }
      nextAiringEpisode { episode airingAt }
    }
  }
}`;

const ANILIST_DETAILS_QUERY = `
query ($id: Int) {
  Media(id: $id, type: ANIME) {
    id idMal format status episodes averageScore genres description(asHtml: false)
    title { romaji english native }
    coverImage { large }
    nextAiringEpisode { episode airingAt }
    relations {
      edges {
        relationType
        node { id format episodes title { romaji english } }
      }
    }
    recommendations(perPage: 10, sort: RATING_DESC) {
      nodes {
        mediaRecommendation { id format averageScore title { romaji english } }
      }
    }
  }
}`;

const ANILIST_SCHEDULE_QUERY = `
query ($from: Int, $to: Int) {
  Page(perPage: 25) {
    airingSchedules(airingAt_greater: $from, airingAt_lesser: $to, sort: TIME) {
      episode
      airingAt
      media { id title { romaji english } isAdult }
    }
  }
}`;

export class PublicAnimeMetadataProvider implements MetadataProvider {
  private readonly anilistUrl: string;
  private readonly jikanUrl: string;
  private readonly anizipUrl: string;
  private readonly kitsuUrl: string;
  private readonly timeoutMs: number;

  constructor(env: Env) {
    const trimSlash = (value: string): string => {
      let end = value.length;
      while (end > 0 && value.charCodeAt(end - 1) === 47) end--;
      return value.slice(0, end);
    };
    this.anilistUrl = env.ANILIST_GRAPHQL_URL ?? 'https://graphql.anilist.co';
    this.jikanUrl = trimSlash(env.JIKAN_API_URL ?? 'https://api.jikan.moe/v4');
    this.anizipUrl = trimSlash(env.ANIZIP_API_URL ?? 'https://api.ani.zip');
    this.kitsuUrl = trimSlash(env.KITSU_API_URL ?? 'https://kitsu.io/api/edge');
    this.timeoutMs = Math.min(4000, Math.max(500, Number(env.REQUEST_TIMEOUT_MS ?? 10000) / 2.5 || 4000));
  }

  private async json<T>(url: string, init: RequestInit = {}, label = 'metadata'): Promise<T> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), this.timeoutMs);
    try {
      const res = await fetch(url, { ...init, signal: controller.signal, headers: {
        Accept: 'application/json', 'User-Agent': ANIDASH_UA, ...init.headers
      }});
      if (!res.ok) throw new Error(label + ':http_' + res.status);
      return await res.json() as T;
    } catch (error) {
      if (controller.signal.aborted) throw new Error(label + ':timeout');
      throw error;
    } finally { clearTimeout(timer); }
  }

  private async postAnilist<T>(query: string, variables: Record<string, unknown>):
    Promise<{ok:true;data:T}|{ok:false;error:string}> {
    try {
      const response = await this.json<{data?:T;errors?:unknown[]}>(this.anilistUrl, {
        method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({query,variables})
      }, 'anilist');
      if (!response.data || response.errors?.length) return {ok:false,error:'anilist:invalid_response'};
      return {ok:true,data:response.data};
    } catch (err) { return {ok:false,error:err instanceof Error ? err.message : 'anilist:network_error'}; }
  }

  private async mapping(idType: 'anilist_id'|'mal_id'|'kitsu_id', id:number):Promise<ZipData|null> {
    try {
      const z = await this.json<ZipData>(`${this.anizipUrl}/mappings?${idType}=${id}`,{},'ani_zip');
      return z.mappings?.[idType] === id ? z : null;
    } catch { return null; }
  }

  private async fillerData(zip:ZipData|null):Promise<Array<{n:number;type:string;arc?:string}>|null>{
    const tvdb=Number(zip?.mappings?.thetvdb_id);
    if(!zip||zip.mappings?.type!=='TV'||!Number.isSafeInteger(tvdb)||tvdb<=0)return null;
    const norm=(s:string)=>s.normalize('NFKC').toLowerCase().replace(/[^a-z0-9]/g,'');
    // Match both a stable external ID and a title to avoid classifying split seasons as another series.
    try{
      const list=await this.json<{shows?:Array<{show:string;name:string;ids?:{tvdb?:number}}> }>(`https://fillerlists.com/api/v1/shows?tvdb=${tvdb}`,{},'fillerlists');
      const names=Object.values(zip.titles??{}).map(norm).filter(Boolean);
      const matches=(list.shows??[]).filter(show=>Number(show.ids?.tvdb)===tvdb&&names.includes(norm(show.name)));
      if(matches.length!==1||!matches[0]||!/^[a-z0-9-]+$/.test(matches[0].show))return null;
      const show=matches[0].show;
      const result=await this.json<{show?:string;ids?:{tvdb?:number};episodes?:Array<{n:number;type:string;arc?:string}>}>(`https://fillerlists.com/data/${show}.json`,{},'fillerlists');
      if(result.show!==show||Number(result.ids?.tvdb)!==tvdb||!Array.isArray(result.episodes))return null;
      return result.episodes.filter(e=>Number.isSafeInteger(e.n)&&e.n>0&&['canon','mixed','anime-canon','filler'].includes(e.type));
    }catch{return null;}
  }

  async getArcs(anilistId:number):Promise<Array<{title:string;start_episode:number;end_episode:number}>|null>{
    const data=await this.fillerData(await this.mapping('anilist_id',anilistId));
    if(!data)return null;
    const arcs:Array<{title:string;start_episode:number;end_episode:number}>=[];
    for(const episode of [...data].sort((a,b)=>a.n-b.n)){
      if(!episode.arc)continue;
      const last=arcs[arcs.length-1];
      if(last&&last.title===episode.arc&&last.end_episode===episode.n-1)last.end_episode=episode.n;
      else arcs.push({title:episode.arc,start_episode:episode.n,end_episode:episode.n});
    }
    return arcs.length?arcs:null;
  }

  private mapZip(z:ZipData):AnimeSummary {
    return {
      anilist_id:z.mappings?.anilist_id ?? null,mal_id:z.mappings?.mal_id ?? null,
      title:z.titles?.en ?? z.titles?.['x-jat'] ?? z.titles?.ja ?? 'Unknown Anime',
      english_title:z.titles?.en ?? null,native_title:z.titles?.ja ?? null,
      format:z.mappings?.type ?? null,status:null,episodes:typeof z.episodeCount==='number' ? z.episodeCount : null,
      average_score:null,genres:[],description:null,cover_image:z.images?.find(x=>x.coverType==='Poster')?.url ?? null,
      next_airing_episode:null,relations:[],recommendations:[],relations_verified:false,
    };
  }

  private async kitsuRelations(id:number):Promise<{relations:AnimeSummary['relations'];partial:boolean}|null>{
    try{
      type Rel={attributes?:{role?:string};relationships?:{destination?:{data?:{type?:string;id?:string}}}};
      const r=await this.json<{data?:Rel[];included?:Array<KitsuEntry&{type?:string}>;links?:{next?:string}}>(
        `${this.kitsuUrl}/anime/${id}/media-relationships?include=destination&page[limit]=20`,{headers:{Accept:'application/vnd.api+json'}},'kitsu_relations');
      if(!Array.isArray(r.data))return null;
      const included=new Map((r.included??[]).filter(x=>x.type==='anime').map(x=>[x.id,x]));
      const relations:AnimeSummary['relations']=[];
      for(const row of r.data){
        const dest=row.relationships?.destination?.data;
        if(dest?.type!=='anime')continue;
        const entry=included.get(dest.id);
        if(!entry||!row.attributes?.role)continue;
        const item=this.mapKitsu(entry);
        const kitsuId=Number(dest.id);
        if(!Number.isSafeInteger(kitsuId)||kitsuId<=0)continue;
        relations.push({relation_type:row.attributes.role.replace(/-/g,'_').toUpperCase(),anilist_id:null,kitsu_id:kitsuId,title:item.title,format:item.format,episodes:item.episodes});
      }
      return {relations,partial:Boolean(r.links?.next)||r.data.some(row=>row.relationships?.destination?.data?.type==='anime'&&!included.has(row.relationships.destination.data.id))};
    }catch{return null;}
  }

  private mapKitsu(entry:KitsuEntry):AnimeSummary {
    const a = entry.attributes ?? {};
    const rating = Number(a.averageRating);
    return {
      anilist_id:null,mal_id:null,title:a.titles?.en ?? a.canonicalTitle ?? 'Unknown Anime',
      english_title:a.titles?.en ?? null,native_title:a.titles?.ja_jp ?? null,
      format:a.subtype?.toUpperCase() ?? null,status:a.status?.toUpperCase() ?? null,
      episodes:typeof a.episodeCount==='number' ? a.episodeCount : null,
      average_score:a.averageRating && Number.isFinite(rating) ? Math.round(rating) : null,
      genres:[],description:a.synopsis ?? null,cover_image:a.posterImage?.large ?? a.posterImage?.medium ?? null,
      next_airing_episode:null,relations:[],recommendations:[],relations_verified:false,
    };
  }

  private mapMedia(m: Record<string, unknown>): AnimeSummary {
    const titleObj = (m.title ?? {}) as Record<string, string | null>;
    const coverObj = (m.coverImage ?? {}) as Record<string, string | null>;
    const nextAir = m.nextAiringEpisode as { episode: number; airingAt: number } | null;
    const relationsEdges = ((m.relations as { edges?: Array<{ relationType: string; node: Record<string, unknown> }> })?.edges ?? []);
    const recNodes = ((m.recommendations as { nodes?: Array<{ mediaRecommendation?: Record<string, unknown> }> })?.nodes ?? []);

    return {
      anilist_id: typeof m.id === 'number' ? m.id : null,
      mal_id: typeof m.idMal === 'number' ? m.idMal : null,
      title: titleObj.english ?? titleObj.romaji ?? titleObj.native ?? 'Unknown Anime',
      english_title: titleObj.english ?? null,
      native_title: titleObj.native ?? null,
      format: typeof m.format === 'string' ? m.format : null,
      status: typeof m.status === 'string' ? m.status : null,
      episodes: typeof m.episodes === 'number' ? m.episodes : null,
      average_score: typeof m.averageScore === 'number' ? m.averageScore : null,
      genres: Array.isArray(m.genres) ? m.genres.filter((g): g is string => typeof g === 'string') : [],
      description: typeof m.description === 'string' ? m.description : null,
      cover_image: coverObj.large ?? null,
      next_airing_episode: nextAir
        ? { episode: nextAir.episode, airing_at: new Date(nextAir.airingAt * 1000).toISOString() }
        : null,
      relations_verified: true,
      relations: relationsEdges.map((edge) => {
        const nt = (edge.node.title ?? {}) as Record<string, string | null>;
        return {
          relation_type: edge.relationType,
          anilist_id: Number(edge.node.id),
          title: nt.english ?? nt.romaji ?? 'Unknown',
          format: typeof edge.node.format === 'string' ? edge.node.format : null,
          episodes: typeof edge.node.episodes === 'number' ? edge.node.episodes : null,
        };
      }),
      recommendations: recNodes
        .map((n) => n.mediaRecommendation)
        .filter((r): r is Record<string, unknown> => Boolean(r))
        .map((r) => {
          const rt = (r.title ?? {}) as Record<string, string | null>;
          return {
            anilist_id: Number(r.id),
            title: rt.english ?? rt.romaji ?? 'Unknown',
            format: typeof r.format === 'string' ? r.format : null,
            average_score: typeof r.averageScore === 'number' ? r.averageScore : null,
          };
        }),
    };
  }

  private mapJikanAnime(item: Record<string, unknown>): AnimeSummary {
    const images = (item.images ?? {}) as { jpg?: { large_image_url?: string; image_url?: string } };
    const genresRaw = Array.isArray(item.genres) ? item.genres : [];
    const score = typeof item.score === 'number' ? Math.round(item.score * 10) : null;
    const titleEng = typeof item.title_english === 'string' ? item.title_english : null;
    const titleDef = typeof item.title === 'string' ? item.title : 'Unknown Anime';
    return {
      anilist_id: null,
      mal_id: typeof item.mal_id === 'number' ? item.mal_id : null,
      title: titleEng ?? titleDef,
      english_title: titleEng,
      native_title: typeof item.title_japanese === 'string' ? item.title_japanese : null,
      format: typeof item.type === 'string' ? item.type.toUpperCase() : null,
      status: typeof item.status === 'string' ? item.status.toUpperCase() : null,
      episodes: typeof item.episodes === 'number' ? item.episodes : null,
      average_score: score,
      genres: genresRaw
        .map((g) => (g && typeof g === 'object' ? (g as { name?: string }).name : null))
        .filter((n): n is string => typeof n === 'string'),
      description: typeof item.synopsis === 'string' ? item.synopsis : null,
      cover_image: images.jpg?.large_image_url ?? images.jpg?.image_url ?? null,
      next_airing_episode: null,
      relations: [],
      recommendations: [],
    };
  }

  async searchAnime(query:string,limit:number):Promise<MetadataResult<AnimeSummary[]>> {
    const capped=Math.min(Math.max(limit,1),20);
    const [ani,jikan,kitsu]=await Promise.allSettled([
      this.postAnilist<{Page?:{media?:Array<Record<string,unknown>>}}>(ANILIST_SEARCH_QUERY,{search:query,perPage:capped}),
      this.json<{data?:Array<Record<string,unknown>>}>(`${this.jikanUrl}/anime?q=${encodeURIComponent(query)}&limit=${capped}&sfw=true`,{},'jikan'),
      this.json<{data?:KitsuEntry[]}>(`${this.kitsuUrl}/anime?filter[text]=${encodeURIComponent(query)}&page[limit]=${capped}`,{headers:{Accept:'application/vnd.api+json'}},'kitsu')
    ]);
    if(ani.status==='fulfilled' && ani.value.ok && Array.isArray(ani.value.data.Page?.media)) {
      const data=ani.value.data.Page.media.map(m=>this.mapMedia(m));
      if(data.length) return {ok:true,data,source:'anilist'};
      if(jikan.status!=='fulfilled' && kitsu.status!=='fulfilled') return {ok:true,data,source:'anilist'};
    }
    const candidates = jikan.status==='fulfilled' && Array.isArray(jikan.value.data) && jikan.value.data.length
      ? jikan.value.data.map(x=>({item:this.mapJikanAnime(x),id:Number(x.mal_id),type:'mal_id' as const}))
      : kitsu.status==='fulfilled' && Array.isArray(kitsu.value.data)
      ? kitsu.value.data.map(x=>({item:this.mapKitsu(x),id:Number(x.id),type:'kitsu_id' as const}))
      : [];
    if(candidates.length){
      // Limit secondary mapping work; only verified cross-provider IDs are populated.
      const data=await Promise.all(candidates.map(async ({item,id,type},index)=>{
        const zip=index<5 && Number.isSafeInteger(id) && id>0 ? await this.mapping(type,id):null;
        return zip ? {...item,anilist_id:zip.mappings?.anilist_id??null,mal_id:zip.mappings?.mal_id??item.mal_id,format:zip.mappings?.type??item.format} : item;
      }));
      return {ok:true,data,source:candidates[0]?.type==='mal_id'?'jikan':'kitsu'};
    }
    if((ani.status==='fulfilled'&&ani.value.ok&&Array.isArray(ani.value.data.Page?.media)) ||
       (jikan.status==='fulfilled'&&Array.isArray(jikan.value.data)) ||
       (kitsu.status==='fulfilled'&&Array.isArray(kitsu.value.data)))
      return {ok:true,data:[],source:'available_provider'};
    return {ok:false,error_code:'metadata_upstream_error',message:'All metadata providers failed or timed out.',upstream_errors:[
      ani.status==='fulfilled'&&!ani.value.ok?ani.value.error:'anilist:unavailable',
      jikan.status==='rejected'?String(jikan.reason):'jikan:invalid_response',
      kitsu.status==='rejected'?String(kitsu.reason):'kitsu:invalid_response'
    ]};
  }

  async getAnimeDetails(anilistId:number):Promise<MetadataResult<AnimeSummary>> {
    const [ani,zip]=await Promise.all([
      this.postAnilist<{Media?:Record<string,unknown>}>(ANILIST_DETAILS_QUERY,{id:anilistId}),
      this.mapping('anilist_id',anilistId)
    ]);
    if(ani.ok&&ani.data.Media) return {ok:true,data:this.mapMedia(ani.data.Media),source:'anilist'};
    if(zip){
      const base=this.mapZip(zip);
      const kitsuId=zip.mappings?.kitsu_id;
      if(kitsuId){
        try{
          const [result,relations]=await Promise.all([this.json<{data?:KitsuEntry}>(`${this.kitsuUrl}/anime/${kitsuId}`,{headers:{Accept:'application/vnd.api+json'}},'kitsu'),this.kitsuRelations(kitsuId)]);
          if(result.data && Number(result.data.id)===kitsuId){
            const enriched=this.mapKitsu(result.data);
            return {ok:true,data:{...enriched,anilist_id:base.anilist_id,mal_id:base.mal_id,format:base.format??enriched.format,episodes:enriched.episodes??base.episodes,cover_image:enriched.cover_image??base.cover_image,relations:relations?.relations??[],relations_verified:relations!==null,relations_partial:relations?.partial??true},source:'ani_zip+kitsu'};
          }
        }catch{}
      }
      return {ok:true,data:base,source:'ani_zip'};
    }
    return {ok:false,error_code:ani.ok?'not_found':'metadata_upstream_error',message:'Verified anime metadata is unavailable.',upstream_errors:[ani.ok?'anilist:not_found':ani.error,'ani_zip:unavailable']};
  }

  async getEpisodes(malId:number|null,anilistId:number|null):Promise<EpisodeInfoItem[]|null> {
    const zip = anilistId!==null ? await this.mapping('anilist_id',anilistId) : malId!==null ? await this.mapping('mal_id',malId) : null;
    const items:EpisodeInfoItem[]=[];
    for(const [key,ep] of Object.entries(zip?.episodes??{})){
      const num=Number(key);
      if(!Number.isSafeInteger(num)||num<=0)continue;
      items.push({episode_number:num,title:ep.title?.en??null,synopsis:ep.summary??null,thumbnail_url:ep.image??null,aired_at:ep.airDateUtc??null,is_filler:null,is_mixed:null});
    }
    const verifiedMal=zip?.mappings?.mal_id??malId;
    const [classifications,jikan]=await Promise.all([
      this.fillerData(zip),
      verifiedMal!==null?this.json<{data?:Array<{mal_id:number;title?:string;aired?:string;filler?:boolean}>}>(`${this.jikanUrl}/anime/${verifiedMal}/episodes`,{},'jikan').catch(()=>null):Promise.resolve(null)
    ]);
    const byNumber=new Map(items.map(x=>[x.episode_number,x]));
    for(const e of jikan?.data??[]){
      if(!Number.isSafeInteger(e.mal_id)||e.mal_id<=0)continue;
      const old=byNumber.get(e.mal_id);
      byNumber.set(e.mal_id,{episode_number:e.mal_id,title:old?.title??e.title??null,synopsis:old?.synopsis??null,thumbnail_url:old?.thumbnail_url??null,aired_at:old?.aired_at??e.aired??null,is_filler:typeof e.filler==='boolean'?e.filler:null,is_mixed:null,classification_source:typeof e.filler==='boolean'?'Jikan':undefined});
    }
    for(const e of classifications??[]){
      const old=byNumber.get(e.n)??{episode_number:e.n,title:null,synopsis:null,thumbnail_url:null,aired_at:null,is_filler:null,is_mixed:null};
      byNumber.set(e.n,{...old,is_filler:e.type==='filler',is_mixed:e.type==='mixed',classification_source:'FillerLists (CC BY-SA 4.0, https://fillerlists.com/data)'});
    }
    return byNumber.size?[...byNumber.values()].sort((a,b)=>a.episode_number-b.episode_number):null;
  }

  async getReleaseSchedule(day?: string): Promise<ScheduleItem[] | null> {
    const nowSec = Math.floor(Date.now() / 1000);
    const windowDays = day ? 1 : 7;
    const ani = await this.postAnilist<{
      Page?: {
        airingSchedules?: Array<{
          episode: number;
          airingAt: number;
          media?: { id: number; isAdult?: boolean; title?: { romaji?: string; english?: string } };
        }>;
      };
    }>(ANILIST_SCHEDULE_QUERY, { from: nowSec, to: nowSec + windowDays * 86400 });
    if (!ani.ok || !ani.data.Page?.airingSchedules) {
      // Fallback is an explicitly partial sample of currently airing titles.
      // Only include exact verified episode timestamps, never extrapolated schedules.
      try{
        const current=await this.json<{data?:KitsuEntry[]}>(`${this.kitsuUrl}/anime?filter[status]=current&page[limit]=5`,{headers:{Accept:'application/vnd.api+json'}},'kitsu_airing');
        const rows=await Promise.all((current.data??[]).slice(0,5).map(async e=>{
          const id=Number(e.id);
          if(!Number.isSafeInteger(id)||id<=0)return [];
          const zip=await this.mapping('kitsu_id',id);
          if(!zip?.mappings?.anilist_id)return [];
          const result:ScheduleItem[]=[];
          for(const [key,episode] of Object.entries(zip.episodes??{})){
            const n=Number(key),time=Date.parse(episode.airDateUtc??'');
            if(Number.isSafeInteger(n)&&n>0&&Number.isFinite(time)&&time>=nowSec*1000&&time<(nowSec+windowDays*86400)*1000)
              result.push({anilist_id:zip.mappings.anilist_id,title:this.mapZip(zip).title,episode:n,airing_at:new Date(time).toISOString(),source:'kitsu+ani_zip',coverage:'partial'});
          }
          return result;
        }));
        const combined=rows.flat().sort((a,b)=>a.airing_at.localeCompare(b.airing_at));
        return combined.length?combined:null;
      }catch{return null;}
    }
    const list = ani.data.Page.airingSchedules;
    return list
      .filter((item) => item.media && !item.media.isAdult)
      .map((item) => ({
        anilist_id: item.media!.id,
        title: item.media!.title?.english ?? item.media!.title?.romaji ?? 'Unknown',
        episode: item.episode,
        airing_at: new Date(item.airingAt * 1000).toISOString(),
      }));
  }
}
