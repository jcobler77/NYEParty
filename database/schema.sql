create table public.items (
  id bigint generated always as identity primary key,
  category text not null check (category in ('Food','Drinks','Supplies','Games')),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  detail text not null default '' check (char_length(detail) <= 160),
  slots int not null default 1 check (slots between 1 and 10),
  sort int not null default 1000,
  added_by text check (char_length(btrim(added_by)) between 1 and 40),
  removed boolean not null default false,
  created_at timestamptz not null default now()
);
create table public.claims (
  id bigint generated always as identity primary key,
  item_id bigint not null references public.items(id),
  name text not null check (char_length(btrim(name)) between 1 and 40),
  note text not null default '' check (char_length(note) <= 160),
  removed boolean not null default false,
  created_at timestamptz not null default now()
);
create index on public.claims (item_id);
create table public.comments (
  id bigint generated always as identity primary key,
  item_id bigint references public.items(id),
  name text not null check (char_length(btrim(name)) between 1 and 40),
  body text not null check (char_length(btrim(body)) between 1 and 400),
  removed boolean not null default false,
  created_at timestamptz not null default now()
);
create index on public.comments (item_id);

-- No double-booking: lock the item, then count its live claims.
create function public.guard_claim() returns trigger
language plpgsql security definer set search_path = '' as $$
declare cap int;
begin
  if new.removed then return new; end if;
  select slots into cap from public.items where id = new.item_id and not removed for update;
  if cap is null then raise exception 'item_gone'; end if;
  if (select count(*) from public.claims where item_id = new.item_id and not removed and id <> new.id) >= cap
    then raise exception 'already_taken'; end if;
  return new;
end $$;
create trigger guard_claim before insert or update on public.claims
  for each row execute function public.guard_claim();

-- Ceiling on rows, in case the link gets loose.
create function public.guard_rows() returns trigger
language plpgsql security definer set search_path = '' as $$
declare n bigint;
begin
  execute format('select count(*) from public.%I', tg_table_name) into n;
  if n >= 500 then raise exception 'list_full'; end if;
  return new;
end $$;
create trigger guard_rows before insert on public.items for each row execute function public.guard_rows();
create trigger guard_rows before insert on public.claims for each row execute function public.guard_rows();
create trigger guard_rows before insert on public.comments for each row execute function public.guard_rows();
revoke execute on function public.guard_claim(), public.guard_rows() from public, anon, authenticated;

alter table public.items enable row level security;
alter table public.claims enable row level security;
alter table public.comments enable row level security;
revoke all on public.items, public.claims, public.comments from anon, authenticated;
grant select on public.items, public.claims, public.comments to anon;
grant insert (category,name,detail,added_by) on public.items to anon;
grant insert (item_id,name,note) on public.claims to anon;
grant insert (item_id,name,body) on public.comments to anon;
grant update (removed) on public.items, public.claims, public.comments to anon;

create policy "read" on public.items for select to anon using (true);
create policy "guests add" on public.items for insert to anon with check (added_by is not null);
create policy "guests hide guest items" on public.items for update to anon using (added_by is not null) with check (added_by is not null);
create policy "read" on public.claims for select to anon using (true);
create policy "claim" on public.claims for insert to anon with check (not removed);
create policy "hide or undo" on public.claims for update to anon using (true) with check (true);
create policy "read" on public.comments for select to anon using (true);
create policy "comment" on public.comments for insert to anon with check (not removed);
create policy "hide or undo" on public.comments for update to anon using (true) with check (true);

alter publication supabase_realtime add table public.items, public.claims, public.comments;

insert into public.items (category,name,detail,slots,sort) values
('Food','Beef tenderloin','5.9 lb, smoked',1,1),
('Food','Potatoes','Dairy-free if possible',1,2),
('Food','Green beans, asparagus, or Brussels sprouts','Pick one and tell us which',1,3),
('Food','Shrimp cocktail','With gluten-free cocktail sauce',1,10),
('Food','Prosciutto-wrapped pear or melon','',1,20),
('Food','Hummus and cut veggies','',1,30),
('Food','Olives and almonds','',1,40),
('Food','Cheese board','With gluten-free crackers',1,50),
('Food','Winter salad','Dressing on the side',1,60),
('Food','Chocolate-dipped strawberries and clementines','Dairy-free dark chocolate',1,70),
('Drinks','Cocktails','Plus mocktails for the kids',1,100),
('Drinks','Prosecco','2 bottles',1,110),
('Drinks','Sparkling cider','3 bottles',1,120),
('Drinks','Ginger beer and club soda','6 cans gluten-free ginger beer, 2 liters club soda',1,130),
('Supplies','Ice','20 lb',1,210),
('Supplies','Slider buns','Regular and gluten-free, in separate bags',1,220),
('Games','A board game','Tell us which one',3,310);
