
create policy "product-images public read"
on storage.objects for select
to anon, authenticated
using (bucket_id = 'product-images');

create policy "product-images service write"
on storage.objects for insert
to service_role
with check (bucket_id = 'product-images');

create policy "product-images service update"
on storage.objects for update
to service_role
using (bucket_id = 'product-images');

create policy "product-images service delete"
on storage.objects for delete
to service_role
using (bucket_id = 'product-images');
