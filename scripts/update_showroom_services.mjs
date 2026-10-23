import fs from 'node:fs';

const filePath = 'src/routes/s.$slug.tsx';
let content = fs.readFileSync(filePath, 'utf8');

const target = `{seller.mode === 'service' && subscriptionActive && (
          <section aria-label="Service portfolio" className="space-y-6">
            {data.services.map(s => (
              <article key={s.id} className="border-b pb-5">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <h2 className="text-lg font-bold">{s.title}</h2>
                  {s.amount !== null && (
                    <span className="font-mono text-sm font-bold text-primary">
                      {formatMoney(Number(s.amount), s.currency_code)}
                    </span>
                  )}
                </div>
                <p className="my-2 text-sm">{s.description}</p>
                <div className="grid grid-cols-2 gap-3">
                  {s.service_media.map((m, i) =>
                    m.media?.kind === 'video' ? (
                      <video key={i} controls className="col-span-2 w-full rounded-xl" src={publicMediaUrl(m.media.storage_path) ?? ''} />
                    ) : (
                      m.media && <img key={i} alt={s.title} className="aspect-square w-full rounded-xl object-cover" src={publicMediaUrl(m.media.storage_path) ?? ''} />
                    )
                  )}
                </div>
                <div className="mt-3 flex flex-wrap items-center gap-2">
                  <Button asChild variant="whatsapp">
                    <a href={whatsappLink(seller.whatsapp_e164, s.title, [])} target="_blank" rel="noopener noreferrer">
                      <MessageCircle className="size-4" />Enquire on WhatsApp
                    </a>
                  </Button>
                  {isOwner && (
                    <Button asChild variant="outline" size="sm">
                      <Link to="/sell">Manage in Studio</Link>
                    </Button>
                  )}
                </div>
              </article>
            ))}
            {!data.services.length && <p className="py-8 text-muted-foreground">No published services yet.</p>}
          </section>
        )}`;

const replacement = `{seller.mode === 'service' && subscriptionActive && (
          <section aria-label="Service portfolio" className="space-y-6">
            {data.services.map((s: any) => (
              <article key={s.id} className="rounded-2xl border bg-card p-6 shadow-sm space-y-4">
                <div className="flex flex-wrap items-start justify-between gap-4">
                  <div>
                    {s.category?.name && (
                      <span className="rounded bg-primary/10 px-2.5 py-0.5 text-xs font-bold uppercase text-primary">
                        {s.category.name}
                      </span>
                    )}
                    <h2 className="mt-2 font-display text-xl font-bold">{s.title}</h2>
                    {(s.city || s.state) && (
                      <p className="mt-0.5 text-xs text-muted-foreground">
                        Coverage: {[s.city, s.state].filter(Boolean).join(', ')}
                      </p>
                    )}
                  </div>
                  {s.amount !== null && (
                    <div className="text-right">
                      <span className="font-mono text-base font-bold text-primary">
                        {s.is_starting_price ? 'From ' : ''}
                        {formatMoney(Number(s.amount), s.currency_code)}
                      </span>
                      {s.price_unit && (
                        <p className="text-[11px] text-muted-foreground">/ {s.price_unit}</p>
                      )}
                    </div>
                  )}
                </div>

                <p className="text-sm leading-relaxed whitespace-pre-line text-foreground/90">
                  {s.description}
                </p>

                {/* Capabilities & Specifications */}
                {s.service_attribute_values && s.service_attribute_values.length > 0 && (
                  <div className="rounded-xl border bg-secondary/20 p-3.5 space-y-1.5">
                    <p className="text-[11px] font-bold uppercase tracking-wider text-muted-foreground">Capabilities & Specs</p>
                    <div className="flex flex-wrap gap-2 pt-1">
                      {s.service_attribute_values.map((v: any) => {
                        const val = v.value_text ?? (v.value_number !== null ? String(v.value_number) : v.value_bool ? 'Yes' : 'No');
                        if (!val) return null;
                        return (
                          <div key={v.id} className="rounded-lg border bg-background/80 px-2.5 py-1 text-xs">
                            <span className="text-muted-foreground font-medium">{v.attr?.label}: </span>
                            <span className="font-semibold text-foreground">{val}{v.attr?.unit ? ' ' + v.attr.unit : ''}</span>
                          </div>
                        );
                      })}
                    </div>
                  </div>
                )}

                {/* Media grid */}
                {s.service_media && s.service_media.length > 0 && (
                  <div className="grid grid-cols-2 gap-3 pt-1">
                    {s.service_media.map((m: any, i: number) =>
                      m.media?.kind === 'video' ? (
                        <video
                          key={i}
                          controls
                          className="col-span-2 aspect-video w-full rounded-xl bg-black object-contain"
                          src={publicMediaUrl(m.media.storage_path) ?? ''}
                        />
                      ) : (
                        m.media && (
                          <img
                            key={i}
                            alt={s.title}
                            className="aspect-square w-full rounded-xl object-cover border"
                            src={publicMediaUrl(m.media.storage_path) ?? ''}
                          />
                        )
                      )
                    )}
                  </div>
                )}

                <div className="mt-2 flex flex-wrap items-center gap-2 border-t pt-3">
                  <Button asChild variant="whatsapp">
                    <a href={whatsappLink(seller.whatsapp_e164, s.title, [])} target="_blank" rel="noopener noreferrer">
                      <MessageCircle className="size-4" /> Enquire on WhatsApp
                    </a>
                  </Button>
                  {isOwner && (
                    <Button asChild variant="outline" size="sm">
                      <Link to="/sell">Manage in Studio</Link>
                    </Button>
                  )}
                </div>
              </article>
            ))}
            {!data.services.length && <p className="py-8 text-muted-foreground">No published services yet.</p>}
          </section>
        )}`;

// Normalize newlines before replacing
const normContent = content.replace(/\r\n/g, '\n');
const normTarget = target.replace(/\r\n/g, '\n');

if (normContent.includes(normTarget)) {
  const newContent = normContent.replace(normTarget, replacement);
  fs.writeFileSync(filePath, newContent);
  console.log('Successfully updated src/routes/s.$slug.tsx');
} else {
  console.error('Target not found in src/routes/s.$slug.tsx');
  process.exit(1);
}
