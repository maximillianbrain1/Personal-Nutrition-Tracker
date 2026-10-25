package com.opennutritracker.ont.opennutritracker

import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.*
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.*
import androidx.health.connect.client.permission.HealthPermission
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.*
import java.time.Instant
import java.time.ZoneId
import kotlin.reflect.KClass

/** Client record IDs scope writes/deletions to the originating profile. */
class WellnessExportBridge(private val activity: MainActivity, engine: FlutterEngine) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private fun types(domain: String): List<KClass<out Record>> = when(domain) {
        "weight" -> listOf(WeightRecord::class)
        "water" -> listOf(HydrationRecord::class)
        "nutrition" -> listOf(NutritionRecord::class)
        "workout" -> listOf(ExerciseSessionRecord::class, TotalCaloriesBurnedRecord::class)
        else -> emptyList()
    }
    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.opennutritracker/health_export")
            .setMethodCallHandler { call, result ->
                scope.launch {
                    try {
                        val client = HealthConnectClient.getOrCreate(activity)
                        if (call.method == "authorize") {
                            // Runtime permission UI is requested by the health plugin from Dart.
                            val domains = call.argument<List<String>>("domains") ?: emptyList()
                            val required = domains.flatMap { types(it) }.map { HealthPermission.getWritePermission(it) }.toSet()
                            result.success(client.permissionController.getGrantedPermissions().containsAll(required))
                            return@launch
                        }
                        val domain = call.argument<String>("domain") ?: error("Missing domain")
                        val id = call.argument<String>("id") ?: error("Missing identity")
                        require(id.startsWith("breakscale:") && types(domain).isNotEmpty())
                        if (call.method == "delete") {
                            types(domain).forEachIndexed { index, type ->
                                client.deleteRecords(type, emptyList(), listOf(if (index == 0) id else "$id:energy"))
                            }
                            result.success(null)
                            return@launch
                        }
                        if (call.method != "upsert") { result.notImplemented(); return@launch }
                        val revision = call.argument<Number>("revision")!!.toLong()
                        val start = Instant.ofEpochMilli(call.argument<Number>("start")!!.toLong())
                        val zone = ZoneId.systemDefault().rules.getOffset(start)
                        fun number(key: String): Double = call.argument<Number>(key)!!.toDouble().also { require(it.isFinite() && it >= 0) }
                        fun optional(key: String): Double? = call.argument<Number>(key)?.toDouble()?.also { require(it.isFinite() && it >= 0) }
                        fun metadata(key: String = id) = Metadata(clientRecordId = key, clientRecordVersion = revision, recordingMethod = Metadata.RECORDING_METHOD_MANUAL_ENTRY)
                        val rows: List<Record> = when (domain) {
                            "weight" -> listOf(WeightRecord(time = start, zoneOffset = zone, weight = Mass.kilograms(number("value")), metadata = metadata()))
                            "water" -> listOf(HydrationRecord(startTime = start, startZoneOffset = zone,
                                endTime = start.plusMillis(1), endZoneOffset = zone, volume = Volume.liters(number("value")), metadata = metadata()))
                            "nutrition" -> listOf(NutritionRecord(startTime = start, startZoneOffset = zone,
                                endTime = start.plusMillis(1), endZoneOffset = zone,
                                energy = optional("energy")?.let { Energy.kilocalories(it) }, protein = optional("protein")?.let { Mass.grams(it) },
                                totalCarbohydrate = optional("carbs")?.let { Mass.grams(it) }, totalFat = optional("fat")?.let { Mass.grams(it) },
                                dietaryFiber = optional("fiber")?.let { Mass.grams(it) }, sugar = optional("sugar")?.let { Mass.grams(it) },
                                sodium = optional("sodium")?.let { Mass.grams(it) }, metadata = metadata()))
                            "workout" -> {
                                val end = Instant.ofEpochMilli(call.argument<Number>("end")!!.toLong())
                                require(end > start)
                                listOf(ExerciseSessionRecord(startTime = start, startZoneOffset = zone,
                                    endTime = end, endZoneOffset = ZoneId.systemDefault().rules.getOffset(end),
                                    exerciseType = when (call.argument<String>("activity")) {
                                        "strength" -> ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING
                                        "bicycling" -> ExerciseSessionRecord.EXERCISE_TYPE_BIKING
                                        "running" -> ExerciseSessionRecord.EXERCISE_TYPE_RUNNING
                                        "dancing" -> ExerciseSessionRecord.EXERCISE_TYPE_DANCING
                                        else -> ExerciseSessionRecord.EXERCISE_TYPE_OTHER_WORKOUT
                                    }, metadata = metadata()),
                                    TotalCaloriesBurnedRecord(startTime = start, startZoneOffset = zone,
                                    endTime = end, endZoneOffset = ZoneId.systemDefault().rules.getOffset(end),
                                    energy = Energy.kilocalories(number("value")), metadata = metadata("$id:energy")))
                            }
                            else -> error("Invalid domain")
                        }
                        client.insertRecords(rows)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("health-export", error.message, null)
                    }
                }
            }
    }
}
