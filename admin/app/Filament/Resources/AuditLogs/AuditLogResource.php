<?php

namespace App\Filament\Resources\AuditLogs;

use App\Filament\Resources\AuditLogs\Pages\ListAuditLogs;
use App\Models\AuditLog;
use App\Models\User;
use App\Services\AuditLogger;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Resources\Resource;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Contracts\View\View;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use UnitEnum;

class AuditLogResource extends Resource
{
    protected static ?string $model = AuditLog::class;

    protected static ?string $slug = 'audit-logs';

    protected static string | UnitEnum | null $navigationGroup = 'Sistema';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedClipboardDocumentList;

    protected static ?int $navigationSort = 2;

    protected static ?string $modelLabel = 'Registro de Auditoría';

    protected static ?string $pluralModelLabel = 'Bitácora de Auditoría';

    protected static ?string $navigationLabel = 'Bitácora de Auditoría';

    protected static ?string $recordTitleAttribute = 'entity_label';

    public static function canCreate(): bool
    {
        return false;
    }

    public static function canEdit(Model $record): bool
    {
        return false;
    }

    public static function canDelete(Model $record): bool
    {
        return false;
    }

    public static function canDeleteAny(): bool
    {
        return false;
    }

    /**
     * @return Builder<AuditLog>
     */
    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with('user');
    }

    public static function table(Table $table): Table
    {
        $actionLabels = AuditLogger::actionLabels();
        $actionColors = AuditLogger::actionColors();
        $entityTypeLabels = AuditLogger::entityTypeLabels();

        return $table
            ->columns([
                TextColumn::make('created_at')
                    ->label('Fecha')
                    ->dateTime('d/m/Y H:i:s')
                    ->sortable(),

                TextColumn::make('user.name')
                    ->label('Usuario')
                    ->default('Sistema')
                    ->searchable()
                    ->sortable(),

                TextColumn::make('action')
                    ->label('Acción')
                    ->badge()
                    ->formatStateUsing(static fn (?string $state): string => $actionLabels[(string) $state] ?? (string) $state)
                    ->color(static fn (?string $state): string => $actionColors[(string) $state] ?? 'gray')
                    ->sortable(),

                TextColumn::make('entity_type')
                    ->label('Entidad')
                    ->badge()
                    ->color('gray')
                    ->formatStateUsing(static fn (?string $state): string => $entityTypeLabels[(string) $state] ?? (string) $state)
                    ->sortable(),

                TextColumn::make('entity_label')
                    ->label('Registro')
                    ->searchable()
                    ->wrap(),
            ])
            ->filters([
                SelectFilter::make('action')
                    ->label('Acción')
                    ->options($actionLabels),

                SelectFilter::make('entity_type')
                    ->label('Entidad')
                    ->options($entityTypeLabels),

                SelectFilter::make('user_id')
                    ->label('Usuario')
                    ->options(static fn (): array => User::query()
                        ->orderBy('name')
                        ->pluck('name', 'id')
                        ->all()),
            ])
            ->defaultSort('created_at', 'desc')
            ->recordActions([
                Action::make('view_changes')
                    ->label('Ver detalles')
                    ->icon(Heroicon::OutlinedEye)
                    ->color('gray')
                    ->modalHeading(static fn (AuditLog $record): string => sprintf(
                        '%s — %s',
                        $actionLabels[$record->action] ?? $record->action,
                        $record->entity_label,
                    ))
                    ->modalSubmitAction(false)
                    ->modalCancelActionLabel('Cerrar')
                    ->modalWidth('2xl')
                    ->modalContent(static fn (AuditLog $record): View => view(
                        'filament.modals.audit-log-changes',
                        [
                            'record' => $record,
                            'actionLabel' => $actionLabels[$record->action] ?? $record->action,
                            'entityTypeLabel' => $entityTypeLabels[$record->entity_type] ?? $record->entity_type,
                            'prettyChanges' => $record->changes !== null
                                ? json_encode($record->changes, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES)
                                : null,
                        ],
                    )),
            ])
            ->toolbarActions([]);
    }

    public static function getPages(): array
    {
        return [
            'index' => ListAuditLogs::route('/'),
        ];
    }
}
