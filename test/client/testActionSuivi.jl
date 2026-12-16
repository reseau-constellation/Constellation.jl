include("../utils.jl")

avecServeurTest() do port, codeSecret
    Constellation.avecClient(port, codeSecret) do client

        # Action sans arguments
        idCompte = Constellation.action(client, "compte.obtIdCompte")
        @test occursin("orbitdb", idCompte)

        # Action avec arguments
        idBd = Constellation.action(client, "bds.créerBd", Dict([("licence", "ODbl-1_0")]))
        @test occursin("orbitdb", idBd)

        # Fonction suivi
        idTableau =
            Constellation.action(client, "bds.ajouterTableau", Dict([("idBd", idBd)]))
        Constellation.action(
            client,
            "bds.sauvegarderNoms",
            Dict([("idBd", idBd), ("noms", Dict([("fr", "Météo"), ("த", "காலநிலை")]))]),
        )

        dicNoms = Dict([])
        réponse =
            Constellation.suivre(client, "bds.suivreNoms", Dict([("idBd", idBd)])) do noms
                dicNoms = noms
            end
        sleep(2)
        @test dicNoms["fr"] == "Météo" && dicNoms["த"] == "காலநிலை"

        # Suivi reste réactif
        Constellation.action(
            client,
            "bds.sauvegarderNoms",
            Dict([("idBd", idBd), ("noms", Dict([("es", "Meteo")]))]),
        )
        sleep(2)
        @test dicNoms["es"] == "Meteo"

        réponse["oublier"]()  # Annuler suivi

        # Suivi n'est plus réactif après `oublier()`
        Constellation.action(
            client,
            "bds.sauvegarderNoms",
            Dict([("idBd", idBd), ("noms", Dict([("हिं", "मौसम")]))]),
        )
        @test !haskey(dicNoms, "हिं")

        # Suivi une seule fois
        nomsUneFois =
            Constellation.suivreUneFois(client, "bds.suivreNoms", Dict([("idBd", idBd)]))
        @test nomsUneFois["हिं"] == "मौसम"

        # Erreur si la fonction n'existe pas
        @test_throws "n'est pas une fonction." Constellation.action(
            client,
            "je.ne.suis.pasUneFonction",
        )

    end
end
