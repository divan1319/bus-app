<div style="display: flex; flex-direction: column; gap: 0.875rem; font-size: 0.875rem;">
    <div style="display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: 0.625rem;">
        <div>
            <div style="font-size: 0.75rem; opacity: 0.7; font-weight: 600;">Fecha</div>
            <div>{{ $record->created_at?->format('d/m/Y H:i:s') ?? '—' }}</div>
        </div>
        <div>
            <div style="font-size: 0.75rem; opacity: 0.7; font-weight: 600;">Usuario</div>
            <div>{{ $record->user?->name ?? 'Sistema' }}</div>
        </div>
        <div>
            <div style="font-size: 0.75rem; opacity: 0.7; font-weight: 600;">Acción</div>
            <div>{{ $actionLabel }}</div>
        </div>
        <div>
            <div style="font-size: 0.75rem; opacity: 0.7; font-weight: 600;">Entidad / ID</div>
            <div>{{ $entityTypeLabel }} {{ $record->entity_id !== null ? '#' . $record->entity_id : '' }}</div>
        </div>
    </div>

    <div>
        <div style="font-size: 0.75rem; opacity: 0.7; font-weight: 600; margin-bottom: 0.375rem;">Detalle de cambios (JSON)</div>
        @if ($prettyChanges !== null && $prettyChanges !== '')
            <pre style="margin: 0; padding: 0.875rem; border-radius: 0.5rem; background: #0f172a; color: #e2e8f0; font-size: 0.8125rem; line-height: 1.5; overflow-x: auto; max-height: 420px; font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;">{{ $prettyChanges }}</pre>
        @else
            <div style="padding: 0.75rem; border-radius: 0.5rem; border: 1px dashed rgba(100, 116, 139, 0.4); opacity: 0.8;">
                Sin detalle adicional registrado.
            </div>
        @endif
    </div>
</div>
