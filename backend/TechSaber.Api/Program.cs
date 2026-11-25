using System.Security.Cryptography;
using Microsoft.Data.SqlClient;
using TechSaber.Api;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddOpenApi();

// Libera o site (Live Server e GitHub Pages) a chamar a API
builder.Services.AddCors(opt => opt.AddDefaultPolicy(p => p
    .AllowAnyOrigin()
    .AllowAnyHeader()
    .AllowAnyMethod()));

// Banco de dados: a conexão fica em appsettings.json (ConnectionStrings:TechSaber)
var conexao = builder.Configuration.GetConnectionString("TechSaber")
    ?? "Server=localhost;Database=plataforma_ensino;Trusted_Connection=True;TrustServerCertificate=True";
builder.Services.AddSingleton(new Banco(conexao));

var app = builder.Build();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}

// O Chrome pede essa permissão quando um site da internet (GitHub Pages) chama o localhost
app.Use(async (contexto, proximo) =>
{
    if (contexto.Request.Headers.ContainsKey("Access-Control-Request-Private-Network"))
        contexto.Response.Headers["Access-Control-Allow-Private-Network"] = "true";
    await proximo();
});

app.UseCors();

// Teste rápido: abre http://localhost:5133/api/status no navegador
app.MapGet("/api/status", async (Banco banco) =>
{
    try
    {
        await banco.Consulta("SELECT 1 AS ok");
        return Results.Ok(new { api = "ok", banco = "ok" });
    }
    catch (SqlException e) { return Banco.Erro(e); }
});


/* =========================================================
   LOGIN E CADASTRO
   ========================================================= */

// Login: a tela escolhe o perfil (aluno, professor ou admin). Usuário inativo não entra.
app.MapPost("/api/auth/login", async (LoginRequest dados, Banco banco) =>
{
    if (string.IsNullOrWhiteSpace(dados.Email) || string.IsNullOrWhiteSpace(dados.Senha))
        return Results.BadRequest(new { mensagem = "Informe e-mail e senha." });

    var perfis = string.IsNullOrWhiteSpace(dados.Perfil)
        ? new[] { "aluno", "professor", "admin" }
        : new[] { dados.Perfil.Trim().ToLower() };

    try
    {
        foreach (var perfil in perfis)
        {
            var linhas = await banco.Procedure("sp_login", ("@perfil", perfil), ("@email", dados.Email.Trim()));
            if (linhas.Count == 0) continue;

            var usuario = linhas[0];
            if (!VerificarSenha(dados.Senha, (string)usuario["senha"]!)) break;

            // registra o acesso do dia (frequência e ofensiva do aluno)
            if (perfil == "aluno")
                await banco.Procedure("sp_registrar_acesso", ("@id_aluno", usuario["id"]));

            return Results.Ok(new
            {
                id = usuario["id"],
                nome = usuario["nome"],
                email = usuario["email"],
                perfil,
                mensagem = "Login realizado com sucesso!"
            });
        }

        return Results.Json(new { mensagem = "E-mail ou senha incorretos, ou acesso desativado." }, statusCode: 401);
    }
    catch (SqlException e) { return Banco.Erro(e); }
})
.WithName("Login");

// Cadastro: só o próprio aluno se cadastra pelo site (perfil sempre aluno)
app.MapPost("/api/alunos/cadastro", async (CadastroRequest dados, Banco banco) =>
{
    if (string.IsNullOrWhiteSpace(dados.Nome) || string.IsNullOrWhiteSpace(dados.Email) || string.IsNullOrWhiteSpace(dados.Senha))
        return Results.BadRequest(new { mensagem = "Preencha nome, e-mail e senha." });

    if (dados.Senha.Length < 6)
        return Results.BadRequest(new { mensagem = "A senha precisa ter pelo menos 6 caracteres." });

    try
    {
        var linhas = await banco.Procedure("sp_cadastrar_aluno",
            ("@nome", dados.Nome.Trim()),
            ("@email", dados.Email.Trim()),
            ("@senha_hash", GerarHashSenha(dados.Senha)));

        var id = linhas[0]["id_aluno"];
        await banco.Procedure("sp_registrar_acesso", ("@id_aluno", id));

        return Results.Created($"/api/alunos/{id}", new
        {
            id,
            nome = dados.Nome.Trim(),
            email = dados.Email.Trim(),
            perfil = "aluno",
            mensagem = "Aluno cadastrado com sucesso!"
        });
    }
    catch (SqlException e) { return Banco.Erro(e); }
})
.WithName("CadastrarAluno");

// Cursos (usados no formulário de nova atividade do professor)
app.MapGet("/api/cursos", async (Banco banco) =>
{
    try
    {
        return Results.Ok(await banco.Consulta(
            "SELECT id_curso, chave, titulo FROM curso WHERE status = 'ativo' ORDER BY id_curso"));
    }
    catch (SqlException e) { return Banco.Erro(e); }
});


/* =========================================================
   PAINEL DO ADMINISTRADOR
   ========================================================= */

// Lista professores ou alunos
app.MapGet("/api/admin/usuarios/{perfil}", async (string perfil, Banco banco) =>
{
    try { return Results.Ok(await banco.Procedure("sp_listar_usuarios", ("@perfil", perfil))); }
    catch (SqlException e) { return Banco.Erro(e); }
});

// Só o administrador cadastra professores
app.MapPost("/api/admin/professores", async (CadastroRequest dados, Banco banco) =>
{
    if (string.IsNullOrWhiteSpace(dados.Nome) || string.IsNullOrWhiteSpace(dados.Email) || string.IsNullOrWhiteSpace(dados.Senha))
        return Results.BadRequest(new { mensagem = "Preencha nome, e-mail e senha." });

    try
    {
        var admin = await banco.Consulta("SELECT TOP 1 id_administrador FROM administrador");
        if (admin.Count == 0)
            return Results.BadRequest(new { mensagem = "Nenhum administrador cadastrado no banco." });

        var linhas = await banco.Procedure("sp_cadastrar_professor",
            ("@id_administrador", admin[0]["id_administrador"]),
            ("@nome", dados.Nome.Trim()),
            ("@email", dados.Email.Trim()),
            ("@senha_hash", GerarHashSenha(dados.Senha)));

        return Results.Created($"/api/admin/professores/{linhas[0]["id_professor"]}", new
        {
            id = linhas[0]["id_professor"],
            nome = dados.Nome.Trim(),
            email = dados.Email.Trim(),
            status = "ativo"
        });
    }
    catch (SqlException e) { return Banco.Erro(e); }
});

// Editar usuário: só nome e e-mail. O perfil não muda.
app.MapPut("/api/admin/usuarios/{perfil}/{id:int}", async (string perfil, int id, EditarRequest dados, Banco banco) =>
{
    if (string.IsNullOrWhiteSpace(dados.Nome) || string.IsNullOrWhiteSpace(dados.Email))
        return Results.BadRequest(new { mensagem = "Preencha nome e e-mail." });

    try
    {
        await banco.Procedure("sp_editar_usuario",
            ("@perfil", perfil), ("@id", id), ("@nome", dados.Nome.Trim()), ("@email", dados.Email.Trim()));
        return Results.Ok(new { mensagem = "Usuário atualizado." });
    }
    catch (SqlException e) { return Banco.Erro(e); }
});

// Ativar ou desativar o acesso (nada é apagado)
app.MapPatch("/api/admin/usuarios/{perfil}/{id:int}/status", async (string perfil, int id, StatusRequest dados, Banco banco) =>
{
    try
    {
        await banco.Procedure("sp_alterar_status_usuario",
            ("@perfil", perfil), ("@id", id), ("@status", dados.Status));
        return Results.Ok(new { mensagem = dados.Status == "ativo" ? "Acesso ativado." : "Acesso desativado." });
    }
    catch (SqlException e) { return Banco.Erro(e); }
});

// Desempenho e frequência de cada aluno
app.MapGet("/api/admin/desempenho", async (Banco banco) =>
{
    try { return Results.Ok(await banco.Procedure("sp_desempenho_alunos", ("@dias", 30))); }
    catch (SqlException e) { return Banco.Erro(e); }
});


/* =========================================================
   PAINEL DO PROFESSOR
   ========================================================= */

// Atividades criadas pelo professor
app.MapGet("/api/professores/{id:int}/atividades", async (int id, Banco banco) =>
{
    try { return Results.Ok(await banco.Procedure("sp_listar_conteudos", ("@id_professor", id))); }
    catch (SqlException e) { return Banco.Erro(e); }
});

// Nova atividade: escolhe o curso, informa título e descrição (sem turma)
app.MapPost("/api/professores/{id:int}/atividades", async (int id, AtividadeRequest dados, Banco banco) =>
{
    if (string.IsNullOrWhiteSpace(dados.Titulo) || dados.IdCurso <= 0)
        return Results.BadRequest(new { mensagem = "Informe o título e o curso da atividade." });

    try
    {
        var linhas = await banco.Procedure("sp_criar_conteudo",
            ("@id_professor", id),
            ("@id_curso", dados.IdCurso),
            ("@titulo", dados.Titulo.Trim()),
            ("@descricao", dados.Descricao?.Trim()));
        return Results.Created($"/api/professores/{id}/atividades", new { id = linhas[0]["id_conteudo"] });
    }
    catch (SqlException e) { return Banco.Erro(e); }
});


// Remover uma atividade do professor (só a dele)
app.MapDelete("/api/professores/{id:int}/atividades/{idAtividade:int}", async (int id, int idAtividade, Banco banco) =>
{
    try
    {
        await banco.Procedure("sp_remover_conteudo", ("@id_professor", id), ("@id_conteudo", idAtividade));
        return Results.Ok(new { mensagem = "Atividade removida." });
    }
    catch (SqlException e) { return Banco.Erro(e); }
});

/* =========================================================
   ALUNO: TRILHA, PROGRESSO E FREQUÊNCIA
   ========================================================= */

// Quantas etapas o aluno concluiu em cada curso
app.MapGet("/api/alunos/{id:int}/progresso", async (int id, Banco banco) =>
{
    try { return Results.Ok(await banco.Procedure("sp_progresso_aluno", ("@id_aluno", id))); }
    catch (SqlException e) { return Banco.Erro(e); }
});

// Trilha de um curso com o histórico do aluno
app.MapGet("/api/alunos/{id:int}/trilha/{curso}", async (int id, string curso, Banco banco) =>
{
    try
    {
        var achado = await banco.Consulta("SELECT id_curso FROM curso WHERE chave = @chave", ("@chave", curso));
        if (achado.Count == 0) return Results.NotFound(new { mensagem = "Curso não encontrado." });
        return Results.Ok(await banco.Procedure("sp_trilha_aluno",
            ("@id_aluno", id), ("@id_curso", achado[0]["id_curso"])));
    }
    catch (SqlException e) { return Banco.Erro(e); }
});

// Conclui uma etapa da trilha (o XP entra uma vez só)
app.MapPost("/api/alunos/{id:int}/etapas", async (int id, EtapaRequest dados, Banco banco) =>
{
    try
    {
        await banco.Procedure("sp_concluir_etapa",
            ("@id_aluno", id),
            ("@curso_chave", dados.Curso),
            ("@ordem", dados.Ordem),
            ("@pontos", dados.Pontos),
            ("@nota", dados.Nota));
        return Results.Ok(new { mensagem = "Etapa registrada." });
    }
    catch (SqlException e) { return Banco.Erro(e); }
});

// Registra o acesso do dia (frequência)
app.MapPost("/api/alunos/{id:int}/acesso", async (int id, Banco banco) =>
{
    try
    {
        await banco.Procedure("sp_registrar_acesso", ("@id_aluno", id));
        return Results.Ok(new { mensagem = "Acesso registrado." });
    }
    catch (SqlException e) { return Banco.Erro(e); }
});


// Assistente de IA (definido em Assistente.cs) - aparece só para o aluno no site
app.MapAssistente();

app.Run();


/* =========================================================
   SENHA: hash PBKDF2 no formato iterações.salt.hash
   ========================================================= */
string GerarHashSenha(string senha)
{
    byte[] salt = RandomNumberGenerator.GetBytes(16);
    byte[] hash = Rfc2898DeriveBytes.Pbkdf2(senha, salt, 100000, HashAlgorithmName.SHA256, 32);
    return $"100000.{Convert.ToBase64String(salt)}.{Convert.ToBase64String(hash)}";
}

bool VerificarSenha(string senha, string hashGuardado)
{
    var partes = hashGuardado.Split('.');
    if (partes.Length != 3) return false;

    int iteracoes = int.Parse(partes[0]);
    byte[] salt = Convert.FromBase64String(partes[1]);
    byte[] hashEsperado = Convert.FromBase64String(partes[2]);

    byte[] hashDigitado = Rfc2898DeriveBytes.Pbkdf2(senha, salt, iteracoes, HashAlgorithmName.SHA256, hashEsperado.Length);
    return CryptographicOperations.FixedTimeEquals(hashDigitado, hashEsperado);
}

record LoginRequest(string Email, string Senha, string? Perfil);
record CadastroRequest(string Nome, string Email, string Senha);
record EditarRequest(string Nome, string Email);
record StatusRequest(string Status);
record AtividadeRequest(int IdCurso, string Titulo, string? Descricao);
record EtapaRequest(string Curso, int Ordem, int Pontos, decimal? Nota);
