import assert from 'node:assert/strict'
import {describe, it} from 'node:test'
import {starter} from '../../src/content/starter.js'
import {applyGarmentFit, starterCard} from '../../src/content/starter-card.js'

describe('starter bodies', () => {
	it('include Female and Male alongside Petite, which stays the default', () => {
		assert.deepEqual(starter.bodies.map((b) => b.name), ['Petite', 'Female', 'Male'])
		assert.equal(new Set(starter.bodies.map((b) => b.id)).size, starter.bodies.length)
	})

	it('store a complete, finite raw identity for every body', () => {
		for (const body of starter.bodies) {
			assert.equal(body.sourceRaw.length, 429, body.id)
			assert(body.sourceRaw.every(Number.isFinite), body.id)
		}
	})

	it('use distinct identities', () => {
		const [petite, female, male] = starter.bodies.map((b) => b.sourceRaw)
		assert.notDeepEqual(female, petite)
		assert.notDeepEqual(male, female)
	})

	it('dress each body from garments in the starter library', () => {
		const known = new Set(starter.garments.map((g) => g.id))
		for (const body of starter.bodies) for (const id of body.outfit ?? []) assert(known.has(id), body.id + ' ' + id)
	})
})

describe('starterCard', () => {
	it('copies the raw identity and sculpt detail without sharing them', () => {
		const recipe = {sourceRaw: [1, 2, 3], detail: {length: 4}}
		const s = starterCard({look: {}, ranges: {}}, recipe)
		assert.deepEqual(s.sourceRaw, [1, 2, 3])
		assert.notEqual(s.sourceRaw, recipe.sourceRaw)
		assert.deepEqual(s.detail, {length: 4})
		assert.notEqual(s.detail, recipe.detail)
		assert.equal(s.custom, true)
		assert.equal(s.ranges.showMeasurements, false)
	})
})

describe('applyGarmentFit', () => {
	it('overrides only the matching garment preset', () => {
		const tee = {preset: 'tourTee', regions: {whole: {fit: {ease: 0, length: 100}}}}
		const jeans = {preset: 'cargo', regions: {whole: {fit: {ease: 0}}}}
		applyGarmentFit({wardrobe: {items: [tee, jeans]}}, {tourTee: {length: 138}})
		assert.deepEqual(tee.regions.whole.fit, {ease: 0, length: 138})
		assert.deepEqual(jeans.regions.whole.fit, {ease: 0})
	})
})
