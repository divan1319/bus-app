<?php

namespace App\Filament\Resources\Users;

use App\Enums\AdminRole;
use App\Filament\Resources\Users\Pages\CreateUser;
use App\Filament\Resources\Users\Pages\EditUser;
use App\Filament\Resources\Users\Pages\ListUsers;
use App\Models\User;
use App\Policies\UserPolicy;
use BackedEnum;
use Closure;
use Filament\Actions\BulkActionGroup;
use Filament\Actions\DeleteAction;
use Filament\Actions\DeleteBulkAction;
use Filament\Actions\EditAction;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Notifications\Notification;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Collection as EloquentCollection;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Collection;
use UnitEnum;

class UserResource extends Resource
{
    protected static ?string $model = User::class;

    protected static string | UnitEnum | null $navigationGroup = 'Sistema';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedUsers;

    protected static ?int $navigationSort = 1;

    protected static ?string $modelLabel = 'Administrador';

    protected static ?string $pluralModelLabel = 'Administradores';

    protected static ?string $navigationLabel = 'Administradores';

    protected static ?string $recordTitleAttribute = 'name';

    public static function canDelete(Model $record): bool
    {
        if ((int) $record->getKey() === (int) auth()->id()) {
            return false;
        }

        if ($record instanceof User && UserPolicy::isLastSuperAdmin($record)) {
            return false;
        }

        return parent::canDelete($record);
    }

    public static function form(Schema $schema): Schema
    {
        return $schema
            ->components([
                Section::make('Datos del Administrador')
                    ->description('Credenciales y rol de acceso para el panel administrativo de Bus App.')
                    ->columns(2)
                    ->schema([
                        TextInput::make('name')
                            ->label('Nombre')
                            ->placeholder('Nombre completo')
                            ->required()
                            ->maxLength(255)
                            ->validationMessages([
                                'required' => 'El nombre es obligatorio.',
                                'max' => 'El nombre no puede exceder los 255 caracteres.',
                            ]),

                        TextInput::make('email')
                            ->label('Correo electrónico')
                            ->placeholder('admin@busapp.org')
                            ->email()
                            ->required()
                            ->maxLength(255)
                            ->unique(
                                table: 'pgsql.users',
                                column: 'email',
                                ignoreRecord: true,
                            )
                            ->validationMessages([
                                'required' => 'El correo electrónico es obligatorio.',
                                'email' => 'Debe ingresar un correo electrónico válido.',
                                'max' => 'El correo electrónico no puede exceder los 255 caracteres.',
                                'unique' => 'Ya existe un administrador registrado con este correo electrónico.',
                            ]),

                        Select::make('role')
                            ->label('Rol')
                            ->options(AdminRole::options())
                            ->default(AdminRole::Operator->value)
                            ->required()
                            ->native(false)
                            ->helperText('Super Admin: control total. Operador: gestiona rutas y exporta. Visor: solo lectura.')
                            ->rules([
                                static fn (?Model $record): Closure => static function (string $attribute, mixed $value, Closure $fail) use ($record): void {
                                    if (! $record instanceof User) {
                                        return;
                                    }

                                    $selectedRole = $value instanceof AdminRole ? $value->value : (string) $value;

                                    if ($selectedRole !== AdminRole::SuperAdmin->value && UserPolicy::isLastSuperAdmin($record)) {
                                        $fail('No puede quitar el rol al último Super Admin del sistema.');
                                    }
                                },
                            ])
                            ->validationMessages([
                                'required' => 'El rol es obligatorio.',
                            ])
                            ->columnSpanFull(),

                        TextInput::make('password')
                            ->label('Contraseña')
                            ->password()
                            ->revealable()
                            ->required(static fn (string $operation): bool => $operation === 'create')
                            ->dehydrated(static fn (?string $state): bool => filled($state))
                            ->minLength(8)
                            ->helperText(static fn (string $operation): string => $operation === 'edit'
                                ? 'Deje este campo vacío para conservar la contraseña actual.'
                                : 'Debe contener al menos 8 caracteres.')
                            ->validationMessages([
                                'required' => 'La contraseña es obligatoria.',
                                'min' => 'La contraseña debe tener al menos 8 caracteres.',
                            ])
                            ->columnSpanFull(),
                    ]),
            ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->columns([
                TextColumn::make('name')
                    ->label('Nombre')
                    ->searchable()
                    ->sortable(),

                TextColumn::make('email')
                    ->label('Correo electrónico')
                    ->searchable()
                    ->sortable(),

                TextColumn::make('role')
                    ->label('Rol')
                    ->badge()
                    ->formatStateUsing(static fn (mixed $state): string => $state instanceof AdminRole
                        ? $state->label()
                        : (AdminRole::tryFrom((string) $state)?->label() ?? (string) $state))
                    ->color(static fn (mixed $state): string => $state instanceof AdminRole
                        ? $state->color()
                        : (AdminRole::tryFrom((string) $state)?->color() ?? 'gray'))
                    ->sortable(),

                TextColumn::make('created_at')
                    ->label('Creado')
                    ->dateTime('d/m/Y H:i')
                    ->sortable(),
            ])
            ->filters([
                SelectFilter::make('role')
                    ->label('Rol')
                    ->options(AdminRole::options()),
            ])
            ->defaultSort('name')
            ->recordActions([
                EditAction::make()
                    ->label('Editar'),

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
            ])
            ->toolbarActions([
                BulkActionGroup::make([
                    DeleteBulkAction::make()
                        ->label('Eliminar seleccionados')
                        ->before(static function (DeleteBulkAction $action, EloquentCollection | Collection $records): void {
                            if ($records->contains(static fn (User $record): bool => (int) $record->getKey() === (int) auth()->id())) {
                                Notification::make()
                                    ->danger()
                                    ->title('Acción no permitida')
                                    ->body('No puede eliminar su propia cuenta de administrador.')
                                    ->send();

                                $action->cancel();

                                return;
                            }

                            $superAdminCount = User::query()->where('role', AdminRole::SuperAdmin->value)->count();
                            $selectedSuperAdmins = $records->filter(static fn (User $record): bool => $record->role === AdminRole::SuperAdmin)->count();

                            if ($selectedSuperAdmins > 0 && ($superAdminCount - $selectedSuperAdmins) < 1) {
                                Notification::make()
                                    ->danger()
                                    ->title('Acción no permitida')
                                    ->body('Debe permanecer al menos un Super Admin activo en el sistema.')
                                    ->send();

                                $action->cancel();
                            }
                        })
                        ->using(static function (DeleteBulkAction $action, EloquentCollection | Collection $records): void {
                            $records->each(static function (User $record) use ($action): void {
                                if ((int) $record->getKey() === (int) auth()->id() || UserPolicy::isLastSuperAdmin($record)) {
                                    $action->reportBulkProcessingFailure();

                                    return;
                                }

                                $record->delete() || $action->reportBulkProcessingFailure();
                            });
                        }),
                ]),
            ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => ListUsers::route('/'),
            'create' => CreateUser::route('/create'),
            'edit' => EditUser::route('/{record}/edit'),
        ];
    }
}
