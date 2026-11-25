using System.Data;
using Microsoft.Data.SqlClient;

namespace TechSaber.Api;

/* Banco.cs
   Faz a ligação da API com o SQL Server (banco plataforma_ensino).
   Toda regra fica nas procedures do banco; aqui só chamamos e lemos o resultado. */
public class Banco
{
    private readonly string _conexao;

    public Banco(string conexao) => _conexao = conexao;

    /* Executa uma procedure e devolve as linhas do resultado */
    public Task<List<Dictionary<string, object?>>> Procedure(string nome, params (string Nome, object? Valor)[] parametros)
        => Executar(nome, CommandType.StoredProcedure, parametros);

    /* Executa um SELECT simples (usado só para leituras pequenas) */
    public Task<List<Dictionary<string, object?>>> Consulta(string sql, params (string Nome, object? Valor)[] parametros)
        => Executar(sql, CommandType.Text, parametros);

    private async Task<List<Dictionary<string, object?>>> Executar(string texto, CommandType tipo, (string Nome, object? Valor)[] parametros)
    {
        await using var conexao = new SqlConnection(_conexao);
        await conexao.OpenAsync();

        await using var comando = new SqlCommand(texto, conexao) { CommandType = tipo };
        foreach (var (nome, valor) in parametros)
            comando.Parameters.AddWithValue(nome, valor ?? DBNull.Value);

        var linhas = new List<Dictionary<string, object?>>();
        await using var leitor = await comando.ExecuteReaderAsync();
        do
        {
            while (await leitor.ReadAsync())
            {
                var linha = new Dictionary<string, object?>();
                for (int i = 0; i < leitor.FieldCount; i++)
                    linha[leitor.GetName(i)] = leitor.IsDBNull(i) ? null : leitor.GetValue(i);
                linhas.Add(linha);
            }
        } while (await leitor.NextResultAsync());

        return linhas;
    }

    /* Transforma um erro do banco numa resposta HTTP com mensagem em português */
    public static IResult Erro(SqlException erro)
    {
        // 50003 = e-mail já cadastrado (procedures); 2627/2601 = valor repetido (UNIQUE)
        if (erro.Number == 50003 || erro.Number == 2627 || erro.Number == 2601)
            return Results.Conflict(new { mensagem = "Este e-mail já está cadastrado." });

        // Demais THROW das procedures (50000 em diante): regra de negócio
        if (erro.Number >= 50000)
            return Results.BadRequest(new { mensagem = erro.Message });

        // 547 = referência inválida (ex.: curso que não existe)
        if (erro.Number == 547)
            return Results.BadRequest(new { mensagem = "Dados inválidos: verifique o curso ou o usuário informado." });

        // Qualquer outro: o banco não está acessível (servidor desligado, nome errado, etc.)
        return Results.Json(
            new { mensagem = "Banco de dados indisponível. Confira se o SQL Server está ligado e se o script foi executado." },
            statusCode: 503);
    }
}
