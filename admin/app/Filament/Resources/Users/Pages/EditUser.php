<?php

namespace App\Filament\Resources\Users\Pages;

use App\Filament\Resources\Users\UserResource;
use App\Models\User;
use App\Policies\UserPolicy;
use Filament\Actions\DeleteAction;
use Filament\Notifications\Notification;
use Filament\Resources\Pages\EditRecord;

class EditUser extends EditRecord
{
    protected static string $resource = UserResource::class;

    protected static ?string $title = 'Editar Administrador';

    protected function getHeaderActions(): array
    {
        return [
            DeleteAction::make()
                ->label('Eliminar')
                ->hidden(static fn (User $record): bool => (int) $record->getKey() === (int) auth()->id() || UserPolicy::isLastSuperAdmin($record))
                ->before(static function (DeleteAction $action, User $record): void {
                    if ((int) $record->getKey() === (int) auth()->id()) {
                        Notification::make()
                            ->danger()
                            ->title('Acción no permitida')
                            ->body('No puede eliminar su propia cuenta de administrador.')
                            ->send();

                        $action->cancel();

                        return;
                    }

                    if (UserPolicy::isLastSuperAdmin($record)) {
                        Notification::make()
                            ->danger()
                            ->title('Acción no permitida')
                            ->body('No puede eliminar al último Super Admin del sistema.')
                            ->send();

                        $action->cancel();
                    }
                }),
        ];
    }
}
